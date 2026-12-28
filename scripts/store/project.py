"""Generate a team-independent Xcode project in dist/store for Mac App Store archives."""
import plistlib
import subprocess
import sys
sys.dont_write_bytecode = True
from starters import write as write_starters
from pathlib import Path

root = Path(__file__).resolve().parents[2]
output = root / "dist/store"
project = output / "BoLearn.xcodeproj"
project.mkdir(exist_ok=True, parents=True)


def write(path, data):
    (output / path).write_bytes(plistlib.dumps(data))


def plist(path):
    return plistlib.loads((root / path).read_bytes())


write_starters(output / "Starter.json")
host = plist("scripts/Info.plist")
widget = plist("scripts/widget/Info.plist")
for key in ("CFBundleVersion", "CFBundleShortVersionString", "LSMinimumSystemVersion"):
    widget[key] = host[key]
for info in (host, widget):
    info["CFBundleIdentifier"] = "$(PRODUCT_BUNDLE_IDENTIFIER)"
    info["CFBundleInfoDictionaryVersion"] = "6.0"
host["CFBundleURLTypes"][0].update(CFBundleURLSchemes=["bolearn-store"], CFBundleURLName="org.bolearn.store.study")
host["LSApplicationCategoryType"] = "public.app-category.education"
host["ITSAppUsesNonExemptEncryption"] = False
write("BoLearn.plist", host)
widget_privacy = plist("scripts/store/PrivacyInfo.xcprivacy")
widget_privacy["NSPrivacyCollectedDataTypes"] = []
widget_privacy["NSPrivacyAccessedAPITypes"] = widget_privacy["NSPrivacyAccessedAPITypes"][:1]
(output / "widget").mkdir(exist_ok=True)
write("widget/PrivacyInfo.xcprivacy", widget_privacy)
write("BoLearnWidget.plist", widget)
write("BoLearn.entitlements", {"com.apple.security.app-sandbox": True, "com.apple.security.network.client": True})
write("BoLearnWidget.entitlements", plist("scripts/widget/BoLearnWidget.entitlements"))
subprocess.run(["swift", "scripts/make-icon.swift", "dist/store/BoLearn.iconset"], cwd=root, check=True)
subprocess.run(["iconutil", "-c", "icns", "BoLearn.iconset"], cwd=output, check=True)

objects = {}
children = []
products = []


def obj(isa, **fields):
    key = f"{len(objects) + 1:024X}"
    objects[key] = dict(isa=isa, **fields)
    return key


def config(**settings):
    configs = [obj("XCBuildConfiguration", name=name, buildSettings=settings) for name in ("Debug", "Release")]
    return obj("XCConfigurationList", buildConfigurations=configs, defaultConfigurationName="Release",
               defaultConfigurationIsVisible="0")


def phase(kind, files, **fields):
    return obj("PBX" + kind + "BuildPhase", buildActionMask="2147483647", runOnlyForDeploymentPostprocessing="0",
               files=[obj("PBXBuildFile", fileRef=f) for f in files], **fields)


def ref(path, kind="sourcecode.swift"):
    key = obj("PBXFileReference", sourceTree="SOURCE_ROOT", path=str(path.relative_to(output)) if path.is_relative_to(output)
              else "../../" + str(path.relative_to(root)), lastKnownFileType=kind)
    children.append(key)
    return key


def target(name, product, kind, product_type, sources, resources=(), dependencies=(), phases=(), **settings):
    file = obj("PBXFileReference", sourceTree="BUILT_PRODUCTS_DIR", explicitFileType=kind, path=product)
    products.append(file)
    steps = [phase("Sources", [ref(p) for p in sources])]
    if resources:
        steps.append(phase("Resources", resources))
    if product == name + ".app" or product == name + ".appex":
        settings.update(INFOPLIST_FILE=name + ".plist", CODE_SIGN_ENTITLEMENTS=name + ".entitlements",
                        ENABLE_HARDENED_RUNTIME="YES", CODE_SIGN_STYLE="Automatic", ENABLE_APP_SANDBOX="YES")
    key = obj("PBXNativeTarget", name=name, productName=name, productReference=file,
              productType="com.apple.product-type." + product_type, buildRules=[], buildPhases=steps + list(phases),
              dependencies=[obj("PBXTargetDependency", target=t) for t in dependencies],
              buildConfigurationList=config(PRODUCT_NAME=name, **settings))
    return key, file


app = root / "Sources/BoLearn"
extension = root / "Widgets/BoLearnWidget"
core, library = target("BoLearnCore", "libBoLearnCore.a", "archive.ar", "library.static",
                       sorted((root / "Sources/BoLearnCore").rglob("*.swift")), SKIP_INSTALL="YES")
daily, plugin = target("BoLearnWidget", "BoLearnWidget.appex", "wrapper.app-extension", "app-extension",
                       sorted(extension.glob("*.swift")) + [app / p for p in
                       ["App/AppLanguage.swift", "App/StudyWidgetRoute.swift", "Design/Theme.swift"]],
                       [ref(extension / "Resources/Localizable.xcstrings", "text.json.xcstrings"),
                        ref(output / "widget/PrivacyInfo.xcprivacy", "text.xml")],
                       PRODUCT_BUNDLE_IDENTIFIER="$(BOLEARN_ID).widget", SKIP_INSTALL="YES",
                       APPLICATION_EXTENSION_API_ONLY="YES")
main, _ = target("BoLearn", "BoLearn.app", "wrapper.application", "application", sorted(app.rglob("*.swift")),
                 [ref(output / "Starter.json", "text.json"), ref(app / "Syntax", "folder"), ref(app / "Catalogs", "folder"), ref(output / "BoLearn.icns", "image.icns"),
                  ref(root / "scripts/store/PrivacyInfo.xcprivacy", "text.xml")] +
                 [ref(p, "text.json.xcstrings") for p in sorted((app / "Catalogs").glob("*.xcstrings"))],
                 [core, daily], [phase("Frameworks", [library]),
                 phase("CopyFiles", [plugin], dstPath="", dstSubfolderSpec="13", name="Embed App Extensions")],
                 PRODUCT_BUNDLE_IDENTIFIER="$(BOLEARN_ID)", ENABLE_OUTGOING_NETWORK_CONNECTIONS="YES")
group = obj("PBXGroup", name="Products", sourceTree="<group>", children=products)
top = obj("PBXGroup", sourceTree="<group>", children=children + [group])
proj = obj("PBXProject", mainGroup=top, productRefGroup=group, targets=[main, core, daily],
           attributes={"BuildIndependentTargetsInParallel": "YES"}, developmentRegion="en",
           knownRegions=["en", "zh-Hans", "ja", "ko"], compatibilityVersion="Xcode 14.0",
           projectDirPath="", projectRoot="", buildConfigurationList=config(
               BOLEARN_ID="org.bolearn.store", SDKROOT="macosx", MACOSX_DEPLOYMENT_TARGET="14.0",
               SWIFT_VERSION="5.0", SWIFT_ACTIVE_COMPILATION_CONDITIONS="APP_STORE",
               DEBUG_INFORMATION_FORMAT="dwarf-with-dsym", SWIFT_OPTIMIZATION_LEVEL="-O",
               SWIFT_COMPILATION_MODE="wholemodule", CLANG_ENABLE_MODULES="YES"))
write("BoLearn.xcodeproj/project.pbxproj", dict(archiveVersion="1", classes={}, objectVersion="56",
                                               objects=objects, rootObject=proj))
