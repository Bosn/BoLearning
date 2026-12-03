#!/usr/bin/env python3
"""Write a fictional BoLearn library for screenshots, design reviews and tests.

Every course, lesson, answer and date is invented. The library has three courses in different states and four weeks
of study history ending at --now (default: the current time), so the same command always describes "today".

    python3 scripts/ci/demo_library.py <folder> [--now 2026-11-28T15:00:00Z]

The library is written to <folder>/learning-data, the layout LearningStore opens.
"""
import argparse
import json
import unicodedata
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

NAMESPACE = uuid.UUID("6F0E2B9A-3C1D-4E5F-8A7B-0C1D2E3F4A5B")
INTERVALS = [1, 3, 7, 14, 30]  # JapaneseReview.intervals


def uid(name):
    """A stable upper-case UUID, so repeated runs describe the same library."""
    return str(uuid.uuid5(NAMESPACE, name)).upper()


def iso(moment):
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def iso_fraction(moment):
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


# MARK: - Outline builders


class Outline:
    def __init__(self, key, title, goal, background, criteria, targetLanguage=None, **extra):
        self.key = key
        self.id = uid(key)
        self.data = {"id": self.id, "title": title, "goal": goal, "background": background, "language": "en",
                     "criteria": criteria, "chapters": [], "branches": [], **extra}
        if targetLanguage:
            self.data["targetLanguage"] = targetLanguage
        self.lessons = {}
        self.branch_ids = {}

    def branch(self, key, title, target, levels):
        assert len(levels) == 5
        self.branch_ids[key] = uid(self.key + "/branch/" + key)
        self.data["branches"].append({"id": self.branch_ids[key], "title": title, "targetLevel": target, "levels": levels})

    def chapter(self, key, title, summary, outcome):
        chapter = {"id": uid(self.key + "/chapter/" + key), "title": title, "summary": summary, "outcome": outcome,
                   "lessons": []}
        self.data["chapters"].append(chapter)
        return chapter

    def lesson(self, chapter, key, title, objective, kind, minutes, level, points, revision="1"):
        lesson = {"id": uid(self.key + "/lesson/" + key), "revision": uid(self.key + "/lesson/" + key + "/r" + revision),
                  "title": title, "objective": objective, "kind": kind, "estimatedMinutes": minutes,
                  "difficultyLevel": level, "points": []}
        for index, (point_title, priority, branch) in enumerate(points):
            lesson["points"].append({"id": uid(self.key + "/point/" + key + "/" + str(index)), "title": point_title,
                                     "priority": priority, "branchID": self.branch_ids[branch]})
        chapter["lessons"].append(lesson)
        self.lessons[key] = lesson
        return lesson

    def point(self, lesson_key, index=0):
        return self.lessons[lesson_key]["points"][index]["id"]


def question(course, lesson_key, key, kind, prompt, options, correct, explanation, hint, point=0, level=2, **fields):
    value = {"id": uid(course.key + "/question/" + lesson_key + "/" + key), "pointID": course.point(lesson_key, point),
             "kind": kind, "prompt": prompt, "options": options, "correctIndices": correct,
             "explanation": explanation, "hint": hint, "difficultyLevel": level}
    value.update(fields)
    return value


def word(course, lesson_key, key, kind, term, reading, meaning, example, prompt, options, correct, explanation, hint,
         point=0, level=1):
    fields = {"term": term, "reading": reading, "meaning": meaning, "example": example}
    if kind == "listening":
        fields["audioText"] = term
    return question(course, lesson_key, key, kind, prompt, options, correct, explanation, hint, point, level, **fields)


def card_id(item):
    term = unicodedata.normalize("NFC", item["term"])
    reading = unicodedata.normalize("NFC", item["reading"])
    return "ja/" + term + "/" + reading


# MARK: - Course 1: a programming course well under way


def go_course():
    c = Outline(
        "go", "Command-Line Tools in Go",
        "Write, test and ship small Go command-line programs that read input, handle errors and do work concurrently.",
        "Comfortable writing short Python scripts. Has read some Go but never built a program with it.",
        ["Build a tool that reads files or standard input and reports a summary.",
         "Cover the tool's behaviour with table-driven tests that pass with go test.",
         "Process independent inputs concurrently and stop cleanly on cancellation."],
        summary="From a first main package to a tested, concurrent tool you can hand to someone else.",
        rationale="Each chapter ends in something that runs, so every new idea is used in a real program within a day.",
        brief={"level": "basics", "depth": "working", "style": "practice", "minutesPerDay": 30,
               "purpose": "Replace a folder of fragile shell scripts with small, tested Go tools."})
    c.branch("basics", "Go fundamentals", 3, [
        "Read a short Go program and name its package, imports and functions",
        "Write small programs with variables, slices, maps and functions",
        "Organize a program with types, methods and interfaces",
        "Choose idiomatic data structures and APIs for a new tool",
        "Review Go code and explain the idiomatic alternative"])
    c.branch("errors", "Errors and testing", 3, [
        "Check a returned error and stop on failure",
        "Return, wrap and compare errors with errors.Is",
        "Write table-driven tests that cover failure cases",
        "Design error types and test helpers for a package",
        "Set the testing approach for a whole codebase"])
    c.branch("concurrency", "Concurrency", 2, [
        "Start a goroutine and wait for it to finish",
        "Pass values between goroutines with channels",
        "Bound parallel work and cancel it with a context",
        "Find and fix a data race with the race detector",
        "Design pipelines that degrade gracefully under load"])
    c.branch("shipping", "Shipping tools", 2, [
        "Run a program with go run",
        "Build named binaries and manage modules",
        "Cross-compile and version a release",
        "Automate builds and checks for every change",
        "Maintain a tool other people depend on"])

    ch1 = c.chapter("first", "First programs", "Packages, variables and reading input.",
                    "Write and run a Go program that reads input and prints a result.")
    c.lesson(ch1, "main", "Packages, main and go run", "Run a one-file program and explain where execution starts.",
             "concept", 20, 1, [("A program starts in package main", 0, "basics"),
                                ("go run compiles and runs in one step", 1, "shipping")])
    c.lesson(ch1, "vars", "Variables, types and zero values", "Declare variables and predict their values before assignment.",
             "concept", 25, 2, [("Short variable declarations with :=", 0, "basics"),
                                ("Every type has a zero value", 1, "basics")])
    c.lesson(ch1, "stdin", "Reading standard input", "Read numbers from standard input and handle bad lines.",
             "lab", 30, 2, [("bufio.Scanner reads input line by line", 0, "basics"),
                            ("strconv converts text to numbers and reports errors", 1, "errors")])
    ch2 = c.chapter("data", "Data and errors", "Slices, maps and errors as ordinary values.",
                    "Combine slices and maps in a function that reports failures honestly.")
    c.lesson(ch2, "slices", "Slices and maps", "Grow a slice and look up a map key safely.",
             "concept", 25, 2, [("append returns the grown slice", 0, "basics"),
                                ("A map lookup returns a second ok value", 0, "basics")])
    c.lesson(ch2, "errors", "Errors are values", "Return, wrap and inspect errors so callers can decide what to do.",
             "concept", 30, 3, [("Return an error as the last result", 0, "errors"),
                                ("Wrap with %w and inspect with errors.Is", 1, "errors"),
                                ("Sentinel errors name expected failures", 2, "errors")])
    c.lesson(ch2, "checkpoint", "Checkpoint: data and errors", "Mix slices, maps and errors in one small function.",
             "checkpoint", 20, 3, [("Combine slices, maps and errors in one function", 1, "basics")])
    ch3 = c.chapter("structure", "Tests and structure", "Table-driven tests, types and interfaces.",
                    "Give a small package its own types and a test suite that runs in under a second.")
    c.lesson(ch3, "tests", "Table-driven tests", "Write one test function that checks many cases, including failures.",
             "concept", 30, 3, [("go test runs functions named TestXxx", 0, "errors"),
                                ("A table of cases keeps tests short and complete", 1, "errors")])
    c.lesson(ch3, "methods", "Structs, methods and interfaces", "Attach behaviour to a type and accept an interface.",
             "concept", 35, 3, [("Methods attach behaviour to a named type", 0, "basics"),
                                ("Interfaces are satisfied implicitly", 1, "basics")])
    c.lesson(ch3, "lab", "Lab: a word-frequency tool", "Build a tool that counts words in its input and prints the top ten.",
             "lab", 40, 3, [("Split a program into small testable functions", 1, "basics"),
                            ("Sort map entries by value", 2, "basics")])
    ch4 = c.chapter("concurrency", "Concurrency and shipping", "Goroutines, contexts and releases.",
                    "Process inputs in parallel, stop on request and publish a binary.")
    c.lesson(ch4, "goroutines", "Goroutines and channels", "Fan work out to goroutines and collect the results.",
             "concept", 35, 4, [("A goroutine runs a function concurrently", 0, "concurrency"),
                                ("Close a channel to signal that no more values follow", 1, "concurrency")], revision="2")
    c.lesson(ch4, "contexts", "Contexts and cancellation", "Stop a group of goroutines when the user presses Control-C.",
             "concept", 30, 4, [("context.WithCancel stops a group of goroutines", 1, "concurrency")], revision="2")
    c.lesson(ch4, "release", "Building and releasing a binary", "Build named binaries for three platforms.",
             "concept", 20, 2, [("go build -o names the output", 2, "shipping"),
                                ("GOOS and GOARCH select the target platform", 3, "shipping")], revision="2")
    return c


GO_SUM = """package main

import (
\t"bufio"
\t"fmt"
\t"os"
\t"strconv"
\t"strings"
)

func main() {
\tscanner := bufio.NewScanner(os.Stdin)
\tsum, largest, seen := 0, 0, false
\tfor scanner.Scan() {
\t\tline := strings.TrimSpace(scanner.Text())
\t\tif line == "" {
\t\t\tcontinue
\t\t}
\t\tn, err := strconv.Atoi(line)
\t\tif err != nil {
\t\t\tfmt.Fprintln(os.Stderr, "not a number:", line)
\t\t\tos.Exit(1)
\t\t}
\t\tsum += n
\t\tif !seen || n > largest {
\t\t\tlargest, seen = n, true
\t\t}
\t}
\tfmt.Println(sum)
\tfmt.Println(largest)
}
"""

GO_STARTER = """package main

import (
\t"bufio"
\t"fmt"
\t"os"
)

func main() {
\tscanner := bufio.NewScanner(os.Stdin)
\tfor scanner.Scan() {
\t\t// Convert each line and keep a running sum and the largest value.
\t\t_ = scanner.Text()
\t}
\tfmt.Println(0)
\tfmt.Println(0)
}
"""

GO_FIRST_TRY = GO_SUM.replace("\t\tif line == \"\" {\n\t\t\tcontinue\n\t\t}\n", "")

GO_CASES = [
    {"input": "3\n9\n4\n", "expected": "16\n9\n", "isSample": True},
    {"input": "", "expected": "0\n0\n", "isSample": False},
    {"input": "-5\n-2\n\n-9\n", "expected": "-16\n-2\n", "isSample": False},
    {"input": "42\n", "expected": "42\n42\n", "isSample": False},
]


def go_questions(c):
    q = {}
    q["main"] = [
        question(c, "main", "entry", "single", "Where does a Go program begin running?",
                 ["In func main of package main", "In the first function of the file", "In func init of any package",
                  "In the function named after the file"], [0],
                 "Execution starts in func main inside package main. init functions run before it but are not the entry point.",
                 "Think about which package name makes a program runnable.", level=1),
        question(c, "main", "run", "boolean", "go run leaves a compiled binary in the current folder.",
                 ["True", "False"], [1],
                 "go run builds into a temporary folder and runs the result; go build writes a binary you keep.",
                 "Compare go run with go build.", point=1, level=1),
    ]
    q["vars"] = [
        question(c, "vars", "short", "single", "Which line declares and initializes count inside a function?",
                 ["count := 0", "count = 0", "var count := 0", "count == 0"], [0],
                 ":= declares and assigns in one step. A plain = assigns to a variable that already exists.",
                 "One operator both declares and assigns.", level=1),
        question(c, "vars", "zero", "multiple", "Which values are the zero values of their types?",
                 ["0 for int", "\"\" for string", "nil for a map", "1 for bool"], [0, 1, 2],
                 "Numbers start at 0, strings at \"\" and maps at nil. A bool starts as false, not 1.",
                 "Zero values are the empty or false-like value of each type.", point=1, level=2),
    ]
    q["stdin"] = [
        question(c, "stdin", "scanner", "single", "What does scanner.Scan() return when the input ends?",
                 ["false", "an io.EOF error", "an empty string", "it blocks forever"], [0],
                 "Scan returns false at the end of input or on an error; check scanner.Err() to tell them apart.",
                 "The loop condition is a bool.", level=2),
        question(c, "stdin", "sum", "go",
                 "Read integers from standard input, one per line, until the input ends. Skip blank lines. Print the sum on the first line and the largest value on the second. When there are no numbers, print 0 on both lines. A line that is not a number is an error: write a message to standard error and exit with status 1.",
                 [], [],
                 "Track the largest value with a flag, because 0 is not a safe starting value when every number is negative.",
                 "What should the largest value start as when all inputs are negative?", point=1, level=3,
                 starterCode=GO_STARTER, referenceCode=GO_SUM,
                 inputFormat="Zero or more lines, each an integer or blank.",
                 outputFormat="Two lines: the sum, then the largest value.", cases=GO_CASES),
    ]
    q["slices"] = [
        question(c, "slices", "append", "single", "Why must you write s = append(s, x) instead of just append(s, x)?",
                 ["append returns a slice that may use a new array", "append only works on a copy",
                  "the compiler requires every result to be used", "append sorts the slice"], [0],
                 "When capacity runs out append allocates a new array and returns a slice that points to it; the old variable still sees the old array.",
                 "Think about what happens when the backing array is full.", level=2),
        question(c, "slices", "ok", "single", "What does v, ok := ages[\"Mira\"] give when the key is missing?",
                 ["v is the zero value and ok is false", "it panics", "v is nil and ok is true", "it returns an error"], [0],
                 "A missing key yields the zero value and ok == false, which is how you tell \"absent\" from \"stored zero\".",
                 "Missing keys never panic.", point=1, level=2),
        question(c, "slices", "nil", "boolean", "You can append to a nil slice without making it first.",
                 ["True", "False"], [0],
                 "append treats a nil slice as empty and allocates as needed. Writing to a nil map, by contrast, panics.",
                 "Compare nil slices with nil maps.", level=2),
    ]
    q["errors"] = [
        question(c, "errors", "last", "single", "Where does an idiomatic Go function put its error result?",
                 ["Last", "First", "In a global variable", "In a panic"], [0],
                 "By convention the error is the last result, so callers write v, err := f().",
                 "Look at how os.Open is declared.", level=1),
        question(c, "errors", "wrap", "multiple", "Which statements about fmt.Errorf(\"read config: %w\", err) are true?",
                 ["errors.Is can still find err inside it", "it adds context to the message",
                  "it discards the original error", "it converts the error to a panic"], [0, 1],
                 "%w keeps the original error in the chain and prefixes context. %v would format it but break errors.Is.",
                 "The verb matters: %w and %v format alike but behave differently.", point=1, level=3),
        question(c, "errors", "sentinel", "single", "Which check is correct for a wrapped os.ErrNotExist?",
                 ["errors.Is(err, os.ErrNotExist)", "err == os.ErrNotExist", "err.Error() == \"not exist\"",
                  "errors.As(err, os.ErrNotExist)"], [0],
                 "errors.Is walks the wrap chain. == only matches the outermost error, which is the wrapper.",
                 "The error you hold is the wrapper, not the original.", point=2, level=3),
        question(c, "errors", "ignore", "boolean", "Assigning an error to _ is a reasonable way to handle a failed file close after writing.",
                 ["True", "False"], [1],
                 "Close can report that buffered data never reached the disk. After writing, check it like any other error.",
                 "What can still go wrong when a written file closes?", level=3),
    ]
    q["checkpoint"] = [
        question(c, "checkpoint", "lookup", "single",
                 "A function returns (map[string]int, error). The caller sees a nil error. What can it assume?",
                 ["The map is ready to read", "The map has at least one entry", "The map is not nil and can be written",
                  "Nothing; it must still check the map"], [0],
                 "A nil error promises a usable result; reading even a nil map is safe, but writing to one would panic.",
                 "Separate what reading needs from what writing needs.", level=3),
        question(c, "checkpoint", "order", "single", "In which order should a loop over lines handle a parse error?",
                 ["Return the error with the line number", "Skip the line silently", "Panic", "Print it and keep going"], [0],
                 "Returning the error with context lets the caller decide; silent skipping hides bad input.",
                 "Who should decide what a bad line means?", level=3),
        question(c, "checkpoint", "range", "boolean", "Ranging over a map visits keys in insertion order.",
                 ["True", "False"], [1],
                 "Map iteration order is unspecified and deliberately varies. Sort the keys when order matters.",
                 "Go randomizes something here on purpose.", level=2),
    ]
    q["tests"] = [
        question(c, "tests", "name", "single", "Which function does go test run?",
                 ["func TestParse(t *testing.T)", "func testParse(t *testing.T)", "func ParseTest()",
                  "func TestParse() error"], [0],
                 "Test functions start with Test, then an upper-case letter, and take a *testing.T.",
                 "The signature has a single parameter.", level=2),
        question(c, "tests", "table", "multiple", "What belongs in a table-driven test's case struct?",
                 ["A name for the case", "The input", "The expected output or error", "The test binary's flags"], [0, 1, 2],
                 "Each row names the case, gives its input and states what should come back; t.Run uses the name.",
                 "Each row is one complete example.", point=1, level=3),
        question(c, "tests", "fatal", "single", "When should a test call t.Fatalf instead of t.Errorf?",
                 ["When continuing would only produce misleading failures", "Always, to stop early",
                  "Never; Fatalf is deprecated", "Only in benchmarks"], [0],
                 "Fatalf stops the current test. Use it when later checks depend on this one, otherwise prefer Errorf so you see every failure.",
                 "Think about what the next lines of the test rely on.", point=1, level=3),
    ]
    q["methods"] = [
        question(c, "methods", "receiver", "single", "Which receiver lets a method change the struct it is called on?",
                 ["A pointer receiver: func (c *Counter) Add()", "A value receiver: func (c Counter) Add()",
                  "Either; Go copies back automatically", "Only an interface receiver"], [0],
                 "A value receiver works on a copy. A pointer receiver modifies the caller's value.",
                 "What does Go pass when the receiver is a value?", level=2),
        question(c, "methods", "implicit", "boolean", "A type must declare which interfaces it implements.",
                 ["True", "False"], [1],
                 "Interfaces are satisfied implicitly: having the methods is enough.", "Look for an implements keyword in Go.",
                 point=1, level=2),
        question(c, "methods", "writer", "single", "Why accept an io.Writer instead of *os.File in a report function?",
                 ["Tests can pass a bytes.Buffer", "It is faster", "Files cannot be written directly", "It avoids errors"], [0],
                 "Accepting the small interface lets callers pass files, buffers or network connections, which makes the function easy to test.",
                 "What would a test want to pass in?", point=1, level=3),
        question(c, "methods", "stringer", "multiple", "Which types satisfy fmt.Stringer?",
                 ["A type with String() string", "A pointer type whose method is String() string", "A type with ToString() string",
                  "A type with String() error"], [0, 1],
                 "Any type with the exact method String() string satisfies it, through a value or pointer receiver.",
                 "The method name and signature must match exactly.", point=1, level=3),
        question(c, "methods", "explain-pointer", "recall",
                 "Explain when a method should take a pointer receiver, and what goes wrong with a value receiver.",
                 [], [],
                 "A value receiver gets a copy, so changes vanish when the method returns. Pointer receivers also avoid copying large structs.",
                 "Think about what the method receives when it is called on a value.", level=3,
                 answer="Use a pointer receiver when the method must change the value it is called on, or when the "
                        "struct is large enough that copying it is wasteful. A value receiver works on a copy, so any "
                        "change it makes is lost when the method returns.",
                 keyPoints=["A value receiver works on a copy", "Changes through a value receiver are lost",
                            "A pointer receiver lets the method modify the caller's value",
                            "Pointer receivers avoid copying large structs"]),
        question(c, "methods", "explain-interface", "recall",
                 "In your own words: how does a Go type come to satisfy an interface?",
                 [], [],
                 "Go checks the method set at compile time; no declaration links the type to the interface.",
                 "Is there a keyword like implements anywhere in Go?", point=1, level=2,
                 answer="A type satisfies an interface simply by having every method the interface lists, with the "
                        "same names and signatures. There is no implements keyword; the compiler checks the methods.",
                 keyPoints=["No implements declaration is needed", "The type must have every method of the interface",
                            "Names and signatures must match exactly"]),
    ]
    q["tests"].append(
        question(c, "tests", "explain-table", "recall",
                 "Describe the parts of a table-driven test and why the pattern helps.",
                 [], [],
                 "One loop runs every row, so adding a case is one line and each failure names its case.",
                 "Picture the slice of structs and the loop over it.", point=1, level=3,
                 answer="A table-driven test declares a slice of cases, each with a name, an input and the expected "
                        "result, then loops over it and runs each case with t.Run. New cases cost one line, and a "
                        "failure reports the name of the case that broke.",
                 keyPoints=["A slice of cases with name, input and expected result", "A loop that runs each case with t.Run",
                            "Adding a case is a single line"]))
    return q


# MARK: - Course 2: everyday Japanese, started recently


def japanese_course():
    c = Outline(
        "ja", "Everyday Japanese: Cafés, Trains and Small Talk",
        "Hold short, polite conversations in Japanese: order food, ask the way, buy tickets and introduce yourself.",
        "Reads hiragana and katakana slowly. Knows a few greetings but has never practised a conversation.",
        ["Order a drink and pay without switching to English.",
         "Ask where something is and follow the answer.",
         "Introduce yourself and keep a two-minute conversation going."],
        targetLanguage="ja",
        summary="Three everyday situations, practised until the polite phrases come without thinking.",
        rationale="Situations come first and grammar follows them, so each lesson ends with something you can say today.",
        brief={"level": "new", "depth": "essentials", "style": "practice", "minutesPerDay": 20,
               "purpose": "Manage a week of travel without a phrasebook."})
    c.branch("vocab", "Everyday vocabulary", 3, [
        "Recognize the words for common places and things",
        "Recall them with their readings",
        "Use them in short sentences",
        "Choose between near-synonyms by situation",
        "Explain the nuance of each word to another learner"])
    c.branch("requests", "Polite requests", 3, [
        "Recognize 〜ください and 〜お願いします",
        "Make a simple request for a thing",
        "Ask for a quantity, size or option",
        "Handle a follow-up question from staff",
        "Adjust politeness to the listener"])
    c.branch("listening", "Listening", 2, [
        "Catch a known word in slow speech",
        "Follow a one-sentence answer",
        "Follow directions with two steps",
        "Follow a short announcement",
        "Follow natural conversation between others"])
    ch1 = c.chapter("around", "Getting around", "Places, directions and tickets.",
                    "Ask where something is and buy a ticket.")
    c.lesson(ch1, "where", "Asking where things are", "Ask where a place is and follow a one-step answer.",
             "concept", 20, 1, [("Words for places and directions", 0, "vocab"),
                                ("〜はどこですか asks where something is", 0, "requests"),
                                ("Catch directions in a short answer", 1, "listening")])
    c.lesson(ch1, "train", "Taking the train", "Ask which line to take and confirm a transfer.",
             "concept", 25, 2, [("Words for trains and transfers", 0, "vocab"),
                                ("〜に乗ります says which train you take", 1, "requests")])
    ch2 = c.chapter("food", "Food and drink", "Cafés, counters and paying.",
                    "Order, choose an option and pay at a café.")
    c.lesson(ch2, "cafe", "Ordering at a café", "Order a drink with a size and say whether it is to go.",
             "concept", 25, 2, [("Words for drinks and counting", 0, "vocab"),
                                ("〜をください and 〜をお願いします", 0, "requests"),
                                ("Answer the staff's follow-up question", 1, "listening")])
    c.lesson(ch2, "paying", "Counting and paying", "Count items and ask for the bill.",
             "concept", 20, 2, [("Counters for things: 一つ, 二つ, 三つ", 1, "vocab"),
                                ("お会計お願いします asks for the bill", 1, "requests")])
    c.lesson(ch2, "review", "Checkpoint: out and about", "Combine directions and requests in one exchange.",
             "checkpoint", 15, 2, [("Mix directions and requests in one exchange", 1, "requests")])
    ch3 = c.chapter("talk", "Small talk", "Introductions and plans.",
                    "Introduce yourself and suggest a plan.")
    c.lesson(ch3, "intro", "Introducing yourself", "Say your name, where you are from and what you do.",
             "concept", 20, 2, [("はじめまして and よろしくお願いします", 0, "requests"),
                                ("Words for jobs and hobbies", 2, "vocab")])
    c.lesson(ch3, "weekend", "Talking about the weekend", "Say what you did with past-tense verbs.",
             "concept", 25, 3, [("〜ました for past actions", 1, "requests"),
                                ("Follow a friend's weekend story", 2, "listening")])
    c.lesson(ch3, "plans", "Making plans", "Suggest a time and place with 〜ませんか.",
             "concept", 25, 3, [("〜ませんか invites someone politely", 1, "requests"),
                                ("Days and times", 3, "vocab")])
    return c


def japanese_questions(c):
    meaning_prompt = "What does this word mean here?\n"
    fill = "Choose the word that completes the sentence.\n"
    listen = "Listen and choose the meaning."
    q = {}
    q["where"] = [
        word(c, "where", "toire", "word", "トイレ", "といれ", "toilet", "トイレはどこですか。",
             meaning_prompt + "トイレ　·　トイレはどこですか。", ["toilet", "entrance", "ticket gate", "lift"], [0],
             "トイレ（といれ）＝ toilet. Restaurants and stations both use this word.", "It is a loanword from English."),
        word(c, "where", "iriguchi", "word", "入口", "いりぐち", "entrance", "入口は右です。",
             meaning_prompt + "入口　·　入口は右です。", ["exit", "entrance", "stairs", "counter"], [1],
             "入口（いりぐち）＝ entrance. 入 means enter; 口 means opening.", "The first kanji means to enter."),
        word(c, "where", "migi", "context", "右", "みぎ", "right", "まっすぐ行って、右です。",
             fill + "まっすぐ行って、（　）に曲がってください。", ["右", "上", "前", "外"], [0],
             "右（みぎ）＝ right. 曲がる means to turn, so a side is needed here.", "You turn towards a side.",
             point=2),
        word(c, "where", "hidari", "listening", "左", "ひだり", "left", "エレベーターは左です。",
             listen, ["left", "right", "straight ahead", "behind"], [0],
             "左（ひだり）＝ left.", "It is the opposite of みぎ.", point=2),
        word(c, "where", "massugu", "context", "まっすぐ", "まっすぐ", "straight ahead", "この道をまっすぐ行きます。",
             fill + "この道を（　）行ってください。", ["まっすぐ", "どこ", "ください", "すみません"], [0],
             "まっすぐ ＝ straight ahead. It describes how you go along the road.", "Which word describes a direction of travel?",
             point=2),
        word(c, "where", "chikaku", "word", "近く", "ちかく", "nearby", "駅の近くにあります。",
             meaning_prompt + "近く　·　コンビニは近くにあります。", ["nearby", "far away", "upstairs", "closed"], [0],
             "近く（ちかく）＝ nearby. 遠く（とおく）is far away.", "The opposite of とおく."),
        question(c, "where", "ask1", "grammar", "Ask a passer-by politely where the toilet is.\n客：すみません。",
                 ["トイレはどこですか。", "トイレをください。", "トイレです。", "トイレに乗ります。"], [0],
                 "〜はどこですか asks where something is. すみません opens the question politely.",
                 "Which ending turns a word into a where-question?", point=1, level=1, sceneID="ask-way", sceneStep=1),
        question(c, "where", "ask2", "grammar",
                 "Thank them after they answer.\n客：トイレはどこですか。\n人：あそこの右です。",
                 ["ありがとうございます。", "いただきます。", "お願いします。", "はじめまして。"], [0],
                 "ありがとうございます thanks someone politely for help.", "You are thanking a stranger.", point=1, level=1,
                 sceneID="ask-way", sceneStep=2),
    ]
    q["train"] = [
        word(c, "train", "densha", "word", "電車", "でんしゃ", "train", "電車で行きます。",
             meaning_prompt + "電車　·　電車で行きます。", ["train", "bus", "taxi", "bicycle"], [0],
             "電車（でんしゃ）＝ train, literally an electric car.", "The first kanji means electricity."),
        word(c, "train", "norikae", "context", "乗り換え", "のりかえ", "transfer", "次の駅で乗り換えです。",
             fill + "次の駅で（　）です。", ["乗り換え", "入口", "お会計", "トイレ"], [0],
             "乗り換え（のりかえ）＝ a transfer between lines.", "You change trains at the next stop."),
        word(c, "train", "tsugi", "listening", "次", "つぎ", "next", "次は終点です。",
             listen, ["next", "last", "first", "this"], [0], "次（つぎ）＝ next.", "Announcements use it before every stop."),
    ]
    q["cafe"] = [
        word(c, "cafe", "koucha", "word", "紅茶", "こうちゃ", "black tea", "紅茶を一つください。",
             meaning_prompt + "紅茶　·　紅茶を一つください。", ["black tea", "green tea", "coffee", "juice"], [0],
             "紅茶（こうちゃ）＝ black tea. Green tea is 緑茶（りょくちゃ）or お茶.", "The first kanji means crimson."),
        word(c, "cafe", "hitotsu", "context", "一つ", "ひとつ", "one (thing)", "コーヒーを一つください。",
             fill + "コーヒーを（　）ください。", ["一つ", "一人", "一枚", "一時"], [0],
             "一つ（ひとつ）counts general things such as drinks on a menu.", "Which counter fits items on a menu?"),
        word(c, "cafe", "mochikaeri", "word", "持ち帰り", "もちかえり", "to go", "持ち帰りでお願いします。",
             meaning_prompt + "持ち帰り　·　持ち帰りでお願いします。", ["to go", "for here", "the bill", "a receipt"], [0],
             "持ち帰り（もちかえり）＝ to take away. Eating in is 店内（てんない）.", "持つ is hold and 帰る is go home."),
        word(c, "cafe", "saizu", "listening", "サイズ", "さいず", "size", "サイズはどうしますか。",
             listen, ["size", "seat", "sugar", "receipt"], [0], "サイズ ＝ size.", "It is a loanword from English."),
        word(c, "cafe", "okaikei", "context", "お会計", "おかいけい", "the bill", "お会計お願いします。",
             fill + "すみません、（　）お願いします。", ["お会計", "持ち帰り", "まっすぐ", "乗り換え"], [0],
             "お会計（おかいけい）＝ the bill. お会計お願いします asks to pay.", "You want to pay now.", point=1),
        question(c, "cafe", "order1", "grammar", "Order one black tea.\n店員：ご注文は？",
                 ["紅茶を一つください。", "紅茶はどこですか。", "紅茶に乗ります。", "紅茶でした。"], [0],
                 "〜を一つください orders one of something politely.", "Use the request ending with を.", point=1, level=2,
                 sceneID="cafe-order", sceneStep=1),
        question(c, "cafe", "order2", "grammar",
                 "Say that you will take it to go.\n客：紅茶を一つください。\n店員：店内でお召し上がりですか。",
                 ["いいえ、持ち帰りでお願いします。", "はい、トイレです。", "一つです。", "右です。"], [0],
                 "持ち帰りでお願いします answers that the order is to go. The で marks the way you want it.",
                 "The staff asked whether you will eat inside.", point=2, level=2, sceneID="cafe-order", sceneStep=2),
    ]
    return q


# MARK: - Course 3: just created, nothing studied


def database_course():
    c = Outline(
        "db", "Relational Database Design from First Principles",
        "Design a normalized schema for a small application, write the queries it needs and explain the trade-offs.",
        "Has used spreadsheets heavily and written a few SELECT statements.",
        ["Turn a written description of an application into tables, keys and constraints.",
         "Write joins and aggregate queries that answer the application's questions.",
         "Explain when to denormalize and what it costs."],
        summary="Model a small lending library end to end, from nouns on a page to indexed queries.",
        rationale="One running example keeps every rule tied to a concrete table you have designed yourself.",
        brief={"level": "basics", "depth": "working", "style": "balanced", "minutesPerDay": 30,
               "purpose": "Design the database for a side project with confidence."})
    c.branch("model", "Data modelling", 3, [
        "Name entities and attributes in a description",
        "Draw tables with primary and foreign keys",
        "Normalize a schema to third normal form",
        "Choose between competing models for a requirement",
        "Review a schema and predict its failure modes"])
    c.branch("sql", "Querying", 3, [
        "Select and filter rows from one table",
        "Join two tables on a key",
        "Aggregate with GROUP BY and HAVING",
        "Write correlated subqueries and window functions",
        "Tune a slow query with an execution plan"])
    c.branch("integrity", "Integrity and performance", 2, [
        "Explain why constraints matter",
        "Add NOT NULL, UNIQUE and foreign key constraints",
        "Choose an index for a common query",
        "Use transactions to keep invariants",
        "Plan a schema migration without downtime"])
    chapters = [
        ("entities", "From nouns to tables", "Entities, attributes and keys.", "Turn a description into a first set of tables.", [
            ("nouns", "Finding entities in a description", "concept", 20, 1, [("Entities are the nouns that have their own facts", 0, "model")]),
            ("keys", "Primary keys", "concept", 25, 2, [("A primary key identifies one row", 0, "model"), ("Prefer stable surrogate keys", 2, "model")]),
        ]),
        ("relations", "Relationships", "One-to-many and many-to-many.", "Connect tables with foreign keys and join tables.", [
            ("foreign", "Foreign keys", "concept", 25, 2, [("A foreign key points to a row in another table", 0, "model")]),
            ("join-table", "Many-to-many with a join table", "concept", 25, 3, [("A join table holds one row per pairing", 1, "model")]),
            ("lab-library", "Lab: model a lending library", "lab", 40, 3, [("Model loans between members and books", 1, "model")]),
        ]),
        ("normal", "Normalization", "Removing repetition safely.", "Normalize a schema to third normal form.", [
            ("1nf", "First normal form", "concept", 20, 2, [("One value per cell", 0, "model")]),
            ("3nf", "Second and third normal forms", "concept", 30, 3, [("Every fact depends on the key", 1, "model")]),
        ]),
        ("queries", "Asking questions", "Joins and aggregates.", "Answer the library's questions with SQL.", [
            ("select", "SELECT and WHERE", "concept", 20, 1, [("Filter rows with WHERE", 0, "sql")]),
            ("joins", "Inner and outer joins", "concept", 30, 3, [("An outer join keeps unmatched rows", 1, "sql")]),
            ("group", "GROUP BY and HAVING", "concept", 25, 3, [("HAVING filters groups after aggregation", 1, "sql")]),
        ]),
        ("integrity", "Integrity and speed", "Constraints, transactions and indexes.", "Keep data correct and queries fast.", [
            ("constraints", "Constraints", "concept", 20, 2, [("Constraints reject impossible data", 1, "integrity")]),
            ("indexes", "Indexes", "concept", 25, 3, [("An index trades write cost for read speed", 2, "integrity")]),
            ("checkpoint", "Checkpoint: the finished schema", "checkpoint", 20, 3, [("Review a schema against its requirements", 3, "integrity")]),
        ]),
    ]
    for key, title, summary, outcome, lessons in chapters:
        chapter = c.chapter(key, title, summary, outcome)
        for lesson_key, lesson_title, kind, minutes, level, points in lessons:
            objective = lesson_title + ": apply it to the lending library example."
            c.lesson(chapter, lesson_key, lesson_title, objective, kind, minutes, level, points)
    return c


# MARK: - Lesson text


def lesson_text(path):
    """Lesson text lives beside this script so it reads as Markdown and stays out of the code."""
    return (Path(__file__).resolve().parent / "demo_lessons" / path).read_text()


GO_SHORT = {
    "main": """# Packages, main and go run

You have a one-file script you want to run without installing anything. In Go, the file has to say that it is a program.

## A program starts in package main

Every Go file belongs to a package. The package named `main` is special: it builds into a program, and its function `main` is where running begins.

```go
package main

import "fmt"

func main() {
\tfmt.Println("hello from a tool")
}
```

<details><summary>What happens if you rename the package to tools?</summary>

`go run` refuses it: a package that is not `main` builds a library, which has nothing to run.
</details>

## go run compiles and runs in one step

`go run hello.go` compiles into a temporary folder and starts the result. Nothing is left behind; use `go build` when you want a binary to keep.

## Recap

- A runnable program is `package main` with `func main()`.
- `go run` builds and runs; `go build` writes a binary.

Next: variables and their zero values.
""",
    "vars": """# Variables, types and zero values

A counter that starts at an unknown value is a bug waiting to happen. Go removes the question: every variable starts at a known value.

## Short variable declarations with :=

Inside a function, `count := 0` declares `count` and gives it a value in one step. Go infers the type from the value.

```go
name := "report.txt"
lines := 0
```

<details><summary>Why does count := 1 fail the second time in the same scope?</summary>

`:=` declares. A second declaration of the same name in the same scope is an error; use `count = 1` to assign.
</details>

## Every type has a zero value

A variable declared without a value holds its type's zero value: `0`, `""`, `false` or `nil`.

| Type | Zero value |
| --- | --- |
| `int` | `0` |
| `string` | `""` |
| `bool` | `false` |
| `map[string]int` | `nil` |

## Recap

- `:=` declares and assigns inside functions.
- Zero values make every variable usable from the start, except writing to a nil map.

Next: reading standard input.
""",
    "stdin": """# Reading standard input

Your tool should work in a pipeline: `cat numbers.txt | sum`. That means reading standard input until it ends.

## What you will use

- `bufio.Scanner` to read one line at a time.
- `strconv.Atoi` to turn a line into an integer, with an error when it cannot.

## Tasks

1. Create a scanner over `os.Stdin` and print every line back. You should see your input echoed.
2. Convert each line with `strconv.Atoi` and keep a running sum.
3. Skip blank lines, and stop with a message on standard error when a line is not a number.

<details><summary>Why not start the largest value at 0?</summary>

Hint: try the input `-5` and `-2`. Solution: track whether you have seen a number yet, and take the first one as the largest.
</details>

## Check your result

`printf "3\\n9\\n4\\n" | go run .` prints `16` and then `9`.

## Recap

- A scanner loop ends when `Scan` returns false.
- Every conversion can fail; handle the error where it happens.

Next: slices and maps.
""",
    "slices": """# Slices and maps

Counting words needs two things: a growing list and a lookup table.

## append returns the grown slice

```go
words := []string{}
words = append(words, "go")
```

<details><summary>What goes wrong with append(words, "go") on its own?</summary>

The result is thrown away. When the array is full, `append` returns a slice over a new array, so you must keep the result.
</details>

## A map lookup returns a second ok value

```go
count, ok := counts["go"]
```

`ok` is false when the key is absent, which separates "missing" from "stored zero".

## Recap

- Always assign the result of `append`.
- Use the two-value lookup when zero is a real value.

Next: errors are values.
""",
    "checkpoint": """# Checkpoint: data and errors

This chapter gave you slices, maps and errors. Together they let a function collect results and say honestly when it could not.

## Mixed review

<details><summary>A function builds a map and returns it with a nil error. Can the caller write to the map?</summary>

Only if the function made it with `make` or a literal. A nil map reads as empty but panics on write.
</details>

<details><summary>Which order should you check: the error or the value?</summary>

The error first. When it is not nil, the value is usually meaningless.
</details>

## Recap

- Check errors before using results.
- Map order is unspecified; sort keys when order matters.

Next: table-driven tests.
""",
}


# MARK: - Study history


class History:
    def __init__(self, now):
        self.now = now
        self.today = now.replace(hour=0, minute=0, second=0, microsecond=0)
        self.events = []
        self.counter = 0

    def day(self, offset, hour, minute=0):
        return self.today - timedelta(days=offset) + timedelta(hours=hour, minutes=minute)

    def add(self, kind, course, moment, lesson=None, details=None, event_id=None):
        assert moment <= self.now, (kind, moment)
        self.counter += 1
        event = {"id": event_id or uid("event/" + str(self.counter)), "date": iso_fraction(moment), "kind": kind,
                 "courseID": course, "details": details or {}}
        if lesson is not None:
            event["lessonID"] = lesson["id"]
            event["revision"] = lesson["revision"]
        self.events.append((moment, event))
        return moment

    def study(self, course, start, minutes, activity, lesson=None):
        end = start + timedelta(minutes=minutes)
        details = {"activity": activity, "start": iso(start), "end": iso(end), "seconds": str(float(minutes * 60))}
        self.add("studyTime", course, end, lesson, details)
        return end

    def answer(self, course, lesson, item, moment, correct=True, hinted=False, guess=False, extra=None):
        details = {"questionID": item["id"], "pointID": item["pointID"], "correct": str(correct).lower(),
                   "hinted": str(hinted).lower()}
        if item["kind"] == "go":
            details.update(extra or {})
        else:
            chosen = item["correctIndices"] if correct else [next(i for i in range(len(item["options"]))
                                                                if i not in item["correctIndices"])]
            details["selectedIndices"] = ",".join(str(i) for i in sorted(chosen))
            details["guess"] = str(guess).lower()
        self.add("answer", course, moment, lesson, details)

    def today_slots(self, minutes_list):
        """Start times of sessions that end before now on today's date, latest last. Sessions that do not fit are
        dropped; shortly after midnight the latest one starts at midnight so that today still counts."""
        slots, end = [], self.now - timedelta(minutes=4)
        for minutes in reversed(minutes_list):
            start = end - timedelta(minutes=minutes)
            if start < self.today:
                if not slots:
                    slots.append(min(self.today, self.now - timedelta(minutes=1)))
                break
            slots.append(start)
            end = start - timedelta(minutes=35)
        return list(reversed(slots))


def card_due(stage, moment):
    start = moment.replace(hour=0, minute=0, second=0, microsecond=0)
    return start + timedelta(days=INTERVALS[stage])


class Cards:
    """Daily vocabulary practice, graded the way JapaneseDailyView grades it."""

    def __init__(self, history, course):
        self.history = history
        self.course = course
        self.last = {}

    def grade(self, item, lesson, moment, correct=True, guess=False, hinted=False):
        card = card_id(item)
        previous = self.last.get(card)
        same_day = previous is not None and previous["moment"].date() == moment.date()
        prior = previous["stage"] if previous else None
        if correct and not (guess or hinted):
            stage = min(len(INTERVALS) - 1, max(0, (-1 if prior is None else prior) + (0 if same_day else 1)))
        else:
            stage = 0
        requeue = (not correct or guess) and not (same_day and previous and previous["retry"])
        due = card_due(stage, moment)
        details = {"questionID": item["id"], "pointID": item["pointID"], "correct": str(correct).lower(),
                   "hinted": str(hinted).lower(), "guess": str(guess).lower(), "cardID": card,
                   "gradeMode": item["kind"], "term": item["term"],
                   "selectedIndices": ",".join(str(i) for i in (item["correctIndices"] if correct else
                                                                [next(i for i in range(4) if i not in item["correctIndices"])])),
                   "stage": str(stage), "due": iso(due), "retryPending": str(requeue).lower(),
                   "isNew": str(previous is None).lower()}
        self.history.add("answer" if lesson else "japaneseReview", self.course, moment, lesson, details)
        self.last[card] = {"moment": moment, "stage": stage, "due": due, "retry": requeue}
        return due


def build(now):
    go, ja, db = go_course(), japanese_course(), database_course()
    goq, jaq = go_questions(go), japanese_questions(ja)
    h = History(now)
    G, J = go.id, ja.id
    L = go.lessons

    def finish_lesson(key, offset, hour, read_minutes, practice_minutes, mistakes=(), hinted=()):
        lesson = L[key]
        start = h.day(offset, hour)
        h.add("sessionOpened", G, start, lesson)
        end = h.study(G, start, read_minutes, "reading", lesson)
        h.add("read", G, end, lesson)
        moment = end + timedelta(minutes=1)
        for item in goq[key]:
            if item["id"] in mistakes:
                h.answer(G, lesson, item, moment, correct=False)
                moment += timedelta(minutes=2)
            if item["kind"] == "go":
                continue
            h.answer(G, lesson, item, moment, correct=True, hinted=item["id"] in hinted)
            moment += timedelta(minutes=2)
        h.study(G, end, practice_minutes, "practice", lesson)

    # Chapter 1 and 2 are complete. A few first attempts were wrong or needed a hint.
    finish_lesson("main", 27, 19, 16, 6)
    finish_lesson("vars", 26, 19, 20, 8, mistakes={goq["vars"][1]["id"]})
    stdin = L["stdin"]
    finish_lesson("stdin", 25, 20, 24, 10)
    go_problem = goq["stdin"][1]
    attempt = h.day(24, 19, 30)
    h.add("sessionOpened", G, attempt, stdin)
    h.add("codeRun", G, attempt + timedelta(minutes=9), stdin,
          {"code": GO_FIRST_TRY, "input": "3\n9\n4\n", "output": "Output\n16\n9", "questionID": go_problem["id"]})
    h.answer(G, stdin, go_problem, attempt + timedelta(minutes=14), correct=False,
             extra={"code": GO_FIRST_TRY, "input": "3\n9\n4\n", "output": "Case 3 · Incorrect",
                    "questionID": go_problem["id"]})
    h.answer(G, stdin, go_problem, attempt + timedelta(minutes=22), correct=True,
             extra={"code": GO_SUM, "input": "3\n9\n4\n", "output": "Case 1 · Correct\nCase 2 · Correct\nCase 3 · Correct\nCase 4 · Correct",
                    "questionID": go_problem["id"]})
    h.study(G, attempt, 24, "practice", stdin)
    finish_lesson("slices", 23, 19, 22, 7, hinted={goq["slices"][1]["id"]})
    h.study(G, h.day(22, 19, 40), 12, "reading", L["slices"])
    # Days 21 and 20 have no study at all.
    finish_lesson("errors", 19, 19, 31, 12, mistakes={goq["errors"][1]["id"]}, hinted={goq["errors"][2]["id"]})
    errors_lesson = L["errors"]
    h.study(G, h.day(18, 7, 40), 14, "reading", errors_lesson)
    finish_lesson("checkpoint", 17, 19, 12, 9, mistakes={goq["checkpoint"][2]["id"]})
    # A later retry of the hinted errors question clears it from review.
    retry = h.day(16, 8)
    h.add("sessionOpened", G, retry, errors_lesson)
    h.answer(G, errors_lesson, goq["errors"][2], retry + timedelta(minutes=3), correct=True)
    h.study(G, retry, 6, "practice", errors_lesson)
    # The lesson was read once more afterwards, so it reopens on its text.
    h.study(G, h.day(15, 7, 50), 9, "reading", errors_lesson)

    # Chapter 3 is under way.
    tests = L["tests"]
    for offset, minutes in ((15, 18), (14, 22), (13, 15)):
        start = h.day(offset, 19, 10)
        h.add("sessionOpened", G, start, tests)
        h.study(G, start, minutes, "reading", tests)
    # Day 12 has no study at all, so the current streak starts on day 11.

    # A passed skill challenge for Go fundamentals at level 2.
    basics = go.data["branches"][0]
    session = {"id": uid("go/challenge/basics/1"), "revision": uid("go/challenge/basics/1/r")}
    assessment = [goq["vars"][1], goq["slices"][0], goq["slices"][1], goq["checkpoint"][0]]
    assessment = [dict(item, id=uid("go/challenge/question/" + item["id"])) for item in assessment]
    for item in assessment:
        item.pop("hint", None)
    challenge_start = h.day(11, 18, 30)
    h.add("challenge", G, challenge_start, session,
          {"branchID": basics["id"], "level": "2", "assessment": json.dumps(assessment, ensure_ascii=False)})
    answer_ids = []
    for index, item in enumerate(assessment):
        h.answer(G, session, item, challenge_start + timedelta(minutes=3 + 2 * index), correct=True)
        answer_ids.append(h.events[-1][1]["id"])
    h.study(G, challenge_start, 14, "challenge", session)
    branch_revisions = sorted(lesson["revision"] for chapter in go.data["chapters"] for lesson in chapter["lessons"]
                              if any(point["branchID"] == basics["id"] for point in lesson["points"]))
    h.add("mastery", G, challenge_start + timedelta(minutes=15), session,
          {"branchID": basics["id"], "level": "2", "revisions": ",".join(branch_revisions),
           "requirements": "\n".join(basics["levels"][:2]), "answerIDs": ",".join(answer_ids),
           "assessment": json.dumps(assessment, ensure_ascii=False)})

    read_tests = h.day(10, 19)
    h.add("sessionOpened", G, read_tests, tests)
    end = h.study(G, read_tests, 25, "reading", tests)
    h.add("read", G, end, tests)
    practice = h.day(9, 19, 20)
    h.add("sessionOpened", G, practice, tests)
    h.answer(G, tests, goq["tests"][0], practice + timedelta(minutes=2), correct=True)
    h.answer(G, tests, goq["tests"][1], practice + timedelta(minutes=5), correct=False)
    h.answer(G, tests, goq["tests"][2], practice + timedelta(minutes=8), correct=True, hinted=True)
    h.study(G, practice, 12, "practice", tests)

    # Feedback on difficulty for a few items.
    def feedback(course_id, lesson, difficulty, moment, item=None, branches=()):
        subject = {"id": (item or lesson)["id"], "kind": "question" if item else "lesson",
                   "title": item["prompt"] if item else lesson["title"], "lessonID": lesson["id"],
                   "revision": lesson["revision"]}
        details = {"difficulty": difficulty, "subjectTitle": subject["title"],
                   "subject": json.dumps(subject, ensure_ascii=False), "branchIDs": ",".join(sorted(branches))}
        if item:
            subject.update({"pointID": item["pointID"], "questionKind": item["kind"]})
            details["subject"] = json.dumps(subject, ensure_ascii=False)
            details["questionID"] = item["id"]
            details["pointID"] = item["pointID"]
        h.add("learningFeedback", course_id, moment, lesson, details)

    feedback(G, errors_lesson, "appropriate", h.day(19, 20, 10),
             branches=[p["branchID"] for p in errors_lesson["points"]])
    feedback(G, tests, "hard", h.day(9, 19, 34), item=goq["tests"][1], branches=[go.branch_ids["errors"]])

    # One outline revision, eight days ago, replaced the last chapter. The previous outline is archived.
    revision_moment = h.day(8, 18, 5)
    previous = json.loads(json.dumps(go.data))
    old = previous["chapters"][3]
    old["title"] = "Concurrency"
    old["summary"] = "Goroutines and channels."
    old["lessons"] = [dict(old["lessons"][0], revision=uid("go/lesson/goroutines/r1"), title="Goroutines"),
                      dict(old["lessons"][2], revision=uid("go/lesson/release/r1"), title="Shipping a binary",
                           points=old["lessons"][2]["points"][:1])]
    previous["updatedAt"] = iso_fraction(h.day(27, 18))
    archive_id = uid("go/archive/1")
    request = "Split concurrency into goroutines and cancellation, and add a lesson on releasing for several platforms."
    archive = {"id": archive_id, "date": iso_fraction(revision_moment), "request": request, "course": previous}
    h.add("outlineRegenerated", G, revision_moment, None, {"archiveID": archive_id, "request": request},
          event_id=archive_id)
    go.data["updatedAt"] = iso_fraction(revision_moment)

    h.study(G, h.day(8, 19), 10, "practice", tests)

    # Structs and methods: read over several evenings, practice opened today and left unfinished.
    methods = L["methods"]
    for offset in (6, 4, 2):
        start = h.day(offset, 19, 15)
        h.add("sessionOpened", G, start, methods)
        h.study(G, start, 20 + offset, "reading", methods)
    h.add("read", G, h.day(2, 19, 45), methods)
    practice_day = h.day(1, 19)
    h.add("sessionOpened", G, practice_day, methods)
    h.answer(G, methods, goq["methods"][0], practice_day + timedelta(minutes=4), correct=True)
    h.answer(G, methods, goq["methods"][1], practice_day + timedelta(minutes=7), correct=False, guess=True)
    h.study(G, practice_day, 11, "practice", methods)
    # Days 7, 5 and 3 had short reviews.
    for offset in (7, 5, 3):
        start = h.day(offset, 20)
        h.add("sessionOpened", G, start, tests)
        h.study(G, start, 8, "practice", tests)

    # Japanese started nine days ago: lessons in the morning, daily cards most days.
    JL = ja.lessons
    cards = Cards(h, J)
    where, cafe, train = JL["where"], JL["cafe"], JL["train"]

    def ja_lesson_session(lesson, offset, minutes, read=True):
        start = h.day(offset, 7, 30)
        h.add("sessionOpened", J, start, lesson)
        end = h.study(J, start, minutes, "reading", lesson)
        if read:
            h.add("read", J, end, lesson)
        return end

    end = ja_lesson_session(where, 9, 18)
    vocab_where = [item for item in jaq["where"] if item["kind"] in ("word", "context", "listening")]
    moment = end + timedelta(minutes=1)
    for index, item in enumerate(vocab_where):
        cards.grade(item, where, moment, correct=index != 3)
        moment += timedelta(minutes=1)
        if index == 3:
            cards.grade(item, where, moment, correct=True)
            moment += timedelta(minutes=1)
    scene = [item for item in jaq["where"] if item["kind"] == "grammar"]
    for item in scene:
        h.answer(J, where, item, moment, correct=True)
        moment += timedelta(minutes=1)
    h.study(J, end, 9, "practice", where)
    feedback(J, where, "appropriate", moment, branches=[p["branchID"] for p in where["points"]])

    end = ja_lesson_session(cafe, 6, 22)
    vocab_cafe = [item for item in jaq["cafe"] if item["kind"] in ("word", "context", "listening")]
    moment = end + timedelta(minutes=1)
    for index, item in enumerate(vocab_cafe[:3]):
        cards.grade(item, cafe, moment, correct=True, guess=index == 2)
        moment += timedelta(minutes=1)
    cafe_scene = [item for item in jaq["cafe"] if item["kind"] == "grammar"]
    h.answer(J, cafe, cafe_scene[0], moment, correct=True)
    h.answer(J, cafe, cafe_scene[1], moment + timedelta(minutes=1), correct=False)
    h.study(J, end, 10, "practice", cafe)

    end = ja_lesson_session(train, 3, 12, read=False)
    vocab_train = jaq["train"]
    cards.grade(vocab_train[0], train, end + timedelta(minutes=1), correct=False)
    cards.grade(vocab_train[0], train, end + timedelta(minutes=2), correct=True)

    # Remaining café words were first met yesterday and are due today.
    start = h.day(1, 7, 40)
    for index, item in enumerate(vocab_cafe[3:]):
        cards.grade(item, cafe, start + timedelta(minutes=index + 1), correct=True)
    h.study(J, start, 7, "reading", cafe)

    # Starter words from the built-in station and café deck.
    starters = [("水", "みず", 1), ("切符", "きっぷ", 2), ("駅", "えき", 3)]
    starter_point = "731F42E8-A1A2-4140-878B-000000000000"
    starter_items = [{"id": "731F42E8-A1A2-4140-878B-%012d" % number, "pointID": starter_point, "kind": "word",
                      "term": term, "reading": reading, "correctIndices": [0]} for term, reading, number in starters]

    # Daily reviews on the days a card falls due, except a couple that are left overdue.
    skipped = {(card_id(vocab_cafe[0]), 2), (card_id(vocab_cafe[1]), 2), (card_id(vocab_where[5]), 5)}
    first_daily = {8: starter_items}
    for offset in range(8, 0, -1):
        moment = h.day(offset, 12, 30)
        reviewed = 0
        for item in first_daily.get(offset, []):
            cards.grade(item, None, moment, correct=True)
            moment += timedelta(minutes=1)
            reviewed += 1
        for item in vocab_where + vocab_cafe + vocab_train[:1] + starter_items:
            state = cards.last.get(card_id(item))
            if not state or state["due"].date() != (h.today - timedelta(days=offset)).date():
                continue
            if (card_id(item), offset) in skipped:
                continue
            missed = item is vocab_where[1] and offset == 5
            cards.grade(item, None if item in starter_items else (where if item in vocab_where else
                        cafe if item in vocab_cafe else train), moment, correct=not missed)
            moment += timedelta(minutes=1)
            reviewed += 1
        if reviewed:
            h.study(J, h.day(offset, 12, 30), 2 + 2 * reviewed, "dailyPractice")
    # Today: a short card session, then the methods practice that is still open.
    slots = h.today_slots([12, 9])
    if len(slots) == 2:
        h.study(J, slots[0], 12, "dailyPractice")
    if slots:
        h.add("sessionOpened", G, slots[-1], methods)
        room = (h.now - slots[-1]).total_seconds() / 60 - 0.5
        if room > 0:
            h.study(G, slots[-1], min(9, room), "practice", methods)

    return {"courses": [go, ja, db], "questions": {go.id: goq, ja.id: jaq}, "history": h, "archive": (go, archive),
            "cards": cards}


LECTURES = {
    "go": {"main": GO_SHORT["main"], "vars": GO_SHORT["vars"], "stdin": GO_SHORT["stdin"], "slices": GO_SHORT["slices"],
           "errors": "go-errors.md", "checkpoint": GO_SHORT["checkpoint"], "tests": "go-tests.md",
           "methods": "go-methods.md"},
    "ja": {"where": "ja-where.md", "cafe": "ja-cafe.md"},
}


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def write(folder, now):
    root = Path(folder) / "learning-data"
    if root.exists() and any(root.iterdir()):
        raise SystemExit(str(root) + " already holds a library")
    result = build(now)
    go, ja, db = result["courses"]
    ja.data["updatedAt"] = iso_fraction(result["history"].day(9, 7))
    db.data["updatedAt"] = iso_fraction(result["history"].day(1, 21, 15))
    write_json(root / "library.json", {"schemaVersion": 2})
    write_json(root / "preferences" / "study-plan.json", {"dailyMinutes": 30, "studyWeekdays": [1, 2, 3, 4, 5, 6, 7]})
    plans = {go.id: ("active", 42), ja.id: ("active", 70), db.id: ("paused", 120)}
    for course in (go, ja, db):
        folder = root / "courses" / course.id
        write_json(folder / "course.json", {"generation": uid(course.key + "/generation"), "course": course.data})
        status, days = plans[course.id]
        write_json(folder / "plan.json", {"status": status, "targetDate": iso(now + timedelta(days=days))})
        questions = result["questions"].get(course.id, {})
        for key, lesson in course.lessons.items():
            material = folder / "lessons" / lesson["id"] / lesson["revision"]
            text = LECTURES.get(course.key, {}).get(key)
            if text:
                material.mkdir(parents=True, exist_ok=True)
                (material / "lecture.md").write_text(lesson_text(text) if text.endswith(".md") else text)
            if key in questions:
                write_json(material / "questions.json", questions[key])
    go_course_data, archive = result["archive"]
    write_json(root / "courses" / go_course_data.id / "archives" / (archive["id"] + ".json"), archive)
    shards = {}
    for moment, event in sorted(result["history"].events, key=lambda pair: pair[0]):
        shards.setdefault(moment.strftime("events/%Y-%m.jsonl"), []).append(event)
    for name, events in shards.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join(json.dumps(event, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n"
                                for event in events))
    return root


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", help="the repository folder; the library is written to <folder>/learning-data")
    parser.add_argument("--now", help="the moment the history ends, in ISO 8601 (default: now)")
    arguments = parser.parse_args()
    if arguments.now:
        now = datetime.fromisoformat(arguments.now.replace("Z", "+00:00")).astimezone(timezone.utc)
    else:
        now = datetime.now(timezone.utc)
    print(write(arguments.folder, now.replace(microsecond=0)))


if __name__ == "__main__":
    main()
