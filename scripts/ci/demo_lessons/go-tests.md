# Table-driven tests

You fixed a bug in `parseDuration` last week, and today a small change brought it back. A test would have caught it in under a second. Go's testing tools are built in, and one idiom keeps the tests short enough that you will actually write them.

## Before you start

- Functions return an error as their last result.
- A slice literal can hold struct values: `[]point{{1, 2}, {3, 4}}`.

## go test runs functions named TestXxx

`go test` compiles every file ending in `_test.go` in the package and runs each function whose name starts with `Test` followed by an upper-case letter. The function takes a `*testing.T`, which reports failures.

```go
func TestParseDuration(t *testing.T) {
	got, err := parseDuration("90s")
	if err != nil {
		t.Fatalf("parseDuration: %v", err)
	}
	if got != 90*time.Second {
		t.Errorf("got %v, want 90s", got)
	}
}
```

<details><summary>Why use t.Fatalf for the error but t.Errorf for the value?</summary>

When parsing fails, `got` is meaningless, so the test should stop. A wrong value is one finding among possibly several, so the test reports it and carries on.
</details>

## A table of cases keeps tests short and complete

A **table-driven test** lists cases as data and runs the same checks over each one. Adding a case is one line, which makes it cheap to cover the edges.

```go
func TestParseDuration(t *testing.T) {
	cases := []struct {
		name    string
		input   string
		want    time.Duration
		wantErr bool
	}{
		{"seconds", "90s", 90 * time.Second, false},
		{"minutes", "2m", 2 * time.Minute, false},
		{"empty", "", 0, true},
		{"unknown unit", "3y", 0, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := parseDuration(tc.input)
			if (err != nil) != tc.wantErr {
				t.Fatalf("error = %v, wantErr %v", err, tc.wantErr)
			}
			if got != tc.want {
				t.Errorf("got %v, want %v", got, tc.want)
			}
		})
	}
}
```

> [!IMPORTANT]
> Give every case a name and run it with `t.Run`. A failure then reads `TestParseDuration/unknown_unit`, and `go test -run 'ParseDuration/empty'` reruns just that case.

<details><summary>Which case is missing from the table above?</summary>

A negative or malformed number such as `"-5s"` or `"s"`. Boundary and malformed inputs are where parsers usually break.
</details>

## Running tests

| Command | What it does |
| --- | --- |
| `go test ./...` | Every package below the current folder |
| `go test -run Parse` | Only tests whose names match `Parse` |
| `go test -v` | Prints each test and subtest as it runs |
| `go test -race` | Adds the data race detector |

> [!WARNING]
> Tests in one package can run in any order. A test that depends on a file or variable another test created will pass on your machine and fail elsewhere.

## Common mistakes

- **Testing only the happy path.** The bug last week was in an error case; give errors their own rows.
- **Comparing errors by message.** Messages change; compare with `errors.Is` or check only that an error occurred.
- **One giant test function.** Subtests with names make failures readable.

## Recap

- `go test` runs `TestXxx(t *testing.T)` functions in `_test.go` files.
- A table of named cases plus `t.Run` covers many inputs in one function.
- Use `t.Fatalf` when continuing makes no sense, `t.Errorf` otherwise.

Next: structs, methods and interfaces.
