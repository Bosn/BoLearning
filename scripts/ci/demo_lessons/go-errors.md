# Errors are values

Your tool reads a settings file before it does anything else. One morning it prints `open settings.toml: no such file or directory` and stops, and a colleague asks whether a missing file should really be fatal. In Go that decision belongs to the caller, and the caller can only make it if your functions report failures as ordinary values it can inspect.

## Before you start

- A function can return several results, and `v, err := f()` receives them.
- `if` statements can begin with a short declaration: `if err := f(); err != nil { … }`.
- `fmt.Errorf` formats a message the way `fmt.Sprintf` does.

## Return an error as the last result

An **error** in Go is any value with the method `Error() string`. A function that can fail returns one as its last result, and returns `nil` there when it succeeds. The caller checks it at once, before touching the other results.

```go
func loadSettings(path string) (Settings, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return Settings{}, err
	}
	return parseSettings(data)
}
```

When the error is not `nil`, the other results are usually zero values and should be ignored. Returning `Settings{}` makes that explicit.

<details><summary>Why check err before using data, even when you expect the file to exist?</summary>

Because `data` is meaningless when `err` is not nil. Checking first keeps every later line free to assume success, and it puts the failure next to the call that caused it.
</details>

## Wrap with %w and inspect with errors.Is

A bare `no such file or directory` does not say what your program was trying to do. **Wrapping** adds that context while keeping the original error inside: `fmt.Errorf("load settings: %w", err)`. The `%w` verb records the original in a chain, and `errors.Is` searches that chain.

```go
settings, err := loadSettings("settings.toml")
if errors.Is(err, fs.ErrNotExist) {
	settings = defaultSettings()
} else if err != nil {
	return fmt.Errorf("start: %w", err)
}
```

> [!IMPORTANT]
> Use `%w`, not `%v`, when callers may need to recognise the cause. Both print the same message, but `%v` turns the original error into plain text and `errors.Is` can no longer find it.

<details><summary>A wrapped error prints "start: load settings: open settings.toml: no such file or directory". What does err == fs.ErrNotExist return?</summary>

`false`. The value you hold is the outermost wrapper. Only `errors.Is(err, fs.ErrNotExist)` looks through every layer of the chain.
</details>

## Sentinel errors name expected failures

A **sentinel error** is a package-level error value that names a failure callers are expected to handle, such as `io.EOF` or `fs.ErrNotExist`. Define your own when a condition is part of your function's normal contract.

```go
var ErrNoSettings = errors.New("no settings file")
```

Keep sentinels few. Each one is a promise that callers may depend on, so changing it later breaks them.

<details><summary>Should a parse error on line 12 of the file be a sentinel?</summary>

No. The line number changes from file to file, so callers cannot compare against one value. Return a wrapped error with the details, or an error type if callers really need the line.
</details>

## Choosing how to report a failure

| Approach | Caller can test for it | Carries details | Use it when |
| --- | --- | --- | --- |
| `errors.New` sentinel | Yes, with `errors.Is` | No | The failure is expected and has no variable parts |
| `fmt.Errorf` with `%w` | Yes, the wrapped cause | Message only | You add context on the way up |
| Custom error type | Yes, with `errors.As` | Yes, as fields | Callers need structured data, such as a line number |
| `panic` | Not normally | Stack trace | The program itself is broken, never for bad input |

## Worked example

You want `loadSettings` to fall back to defaults when the file is missing, but to stop with a clear message when the file exists and is malformed.

1. Return the error from `os.ReadFile` unchanged inside `loadSettings`. The function cannot know whether a missing file is acceptable, so it should not decide.
2. Wrap the parse error with the file name: `fmt.Errorf("parse %s: %w", path, err)`. The person reading the message needs to know which file to fix.
3. In `main`, test `errors.Is(err, fs.ErrNotExist)` first and use the defaults. Only the program as a whole knows that defaults are acceptable.
4. For any other error, print it to standard error and exit with status 1. A malformed file is a real problem that a default would hide.

```go
func main() {
	settings, err := loadSettings("settings.toml")
	switch {
	case errors.Is(err, fs.ErrNotExist):
		settings = defaultSettings()
	case err != nil:
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	run(settings)
}
```

> [!WARNING]
> Do not log an error and also return it. The caller will log it again, and one failure appears twice in the output with different context. Handle an error once: either deal with it, or wrap it and pass it up.

## Common mistakes

- **Comparing with `==` after wrapping.** It works until someone adds context one layer down. Use `errors.Is` from the start.
- **Formatting with `%v` instead of `%w`.** The message looks right, so the bug hides until a caller tries to recognise the cause.
- **Discarding the error from `Close` after writing.** A buffered write can fail at close time; check it like any other error.
- **Starting messages with a capital letter or ending them with punctuation.** Wrapped messages are joined with colons, so each part should read as a fragment.

## Recap

- An error is a value; return it last and check it immediately.
- Wrap with `%w` to add context without losing the cause.
- Test causes with `errors.Is`, never with `==` on a wrapped error.
- Sentinels name expected failures; keep them few and stable.
- Handle each error once.

Next: a checkpoint that combines slices, maps and errors.
