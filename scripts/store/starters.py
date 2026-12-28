"""Package complete offline lessons only. Never copy a learner library or seed progress."""
import json
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ci"))
import demo_library as lessons


def starter(course, questions, keys, title, goal, criteria):
    data = course.data
    data.update(title=title, goal=goal, criteria=criteria, summary=goal, background="",
                updatedAt="2026-01-01T00:00:00Z")
    for key in ("brief", "rationale"):
        data.pop(key, None)
    selected = [course.lessons[k] for k in keys]
    for chapter in data["chapters"]:
        chapter["lessons"] = [item for item in chapter["lessons"] if item in selected]
        if course.key == "ja" and chapter["lessons"]:
            chapter.update(title=chapter["lessons"][0]["title"], summary=chapter["lessons"][0]["objective"],
                           outcome=chapter["lessons"][0]["objective"])
    data["chapters"] = [chapter for chapter in data["chapters"] if chapter["lessons"]]
    branches = {p["branchID"] for item in selected for p in item["points"]}
    data["branches"] = [b for b in data["branches"] if b["id"] in branches]
    materials = {}
    for key in keys:
        text = lessons.LECTURES[course.key][key]
        if text.endswith(".md"):
            text = lessons.lesson_text(text)
        text = re.sub(r"(?m)^Next: .*?$", "", text).rstrip()
        items = [q for q in questions[key] if q["kind"] not in ("go", "recall")]
        if key == "stdin":
            items.append(lessons.question(course, key, "conversion", "single",
                         'What does strconv.Atoi("3x") return?', ["3 and nil", "0 and a non-nil error", "3 and an error"],
                         [1], "Atoi needs a complete decimal integer. The x makes the syntax invalid.",
                         "Consider whether Atoi accepts a numeric prefix.", point=1))
        materials[course.lessons[key]["id"]] = dict(lecture=text, questions=items)
    return dict(course=data, materials=materials)


def write(destination):
    ja = lessons.japanese_course()
    go = lessons.go_course()
    courses = [
        starter(ja, lessons.japanese_questions(ja), ["where", "cafe"],
                "Japanese for a Day Out", "Ask for directions and order a drink in Japanese.",
                ["Understand a one-step direction.", "Order a drink and answer a follow-up question."]),
        starter(go, lessons.go_questions(go), ["main", "vars", "stdin", "slices", "errors", "checkpoint"],
                "Reading Go Programs", "Trace a small Go program from input to error handling.",
                ["Predict the output of a short program.", "Recognize missing map keys and handle errors."])
    ]
    destination.write_text(json.dumps(courses, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    write(Path(sys.argv[1]))
