# Structs, methods and interfaces

Your report function writes to `os.Stdout`, so its test has to capture the terminal. Changing one parameter type to an interface makes the function testable with a buffer and usable with a file or a network connection.

## Before you start

- Table-driven tests check many cases in one function.
- Errors are returned as the last result.

## Methods attach behaviour to a named type

A **method** is a function with a receiver: the value it is called on. A pointer receiver lets the method change that value.

```go
type Counter struct{ counts map[string]int }

func (c *Counter) Add(word string) {
	if c.counts == nil {
		c.counts = map[string]int{}
	}
	c.counts[word]++
}
```

<details><summary>What would happen with a value receiver, func (c Counter) Add?</summary>

The method would receive a copy. Creating the map would change only the copy, so the caller's `Counter` would stay empty.
</details>

## Interfaces are satisfied implicitly

An **interface** lists methods. Any type that has them satisfies the interface, with no declaration. `io.Writer` needs one method, `Write([]byte) (int, error)`, and files, buffers and network connections all have it.

```go
func Report(w io.Writer, c *Counter) error {
	for word, n := range c.counts {
		if _, err := fmt.Fprintf(w, "%s %d\n", word, n); err != nil {
			return err
		}
	}
	return nil
}
```

> [!IMPORTANT]
> Accept the smallest interface that does the job, and return concrete types. Callers then pass whatever they have, and you keep the freedom to add methods to your own types.

| Parameter type | A test can pass | Production can pass |
| --- | --- | --- |
| `*os.File` | A temporary file | A file |
| `io.Writer` | `&bytes.Buffer{}` | A file, a socket, a compressor |
| `fmt.Stringer` | Any value with `String()` | Any value with `String()` |

> [!WARNING]
> An interface holding a nil pointer is not itself nil. Returning a typed nil pointer as an `error` makes `err != nil` true. Return a literal `nil` instead.

## Common mistakes

- **Mixing value and pointer receivers on one type.** Pick pointer receivers when any method needs to modify the value.
- **Defining interfaces before there are two implementations.** Let the consumer define the small interface it needs.

## Recap

- Methods have receivers; pointer receivers modify the original.
- Interfaces are satisfied by having the methods.
- Accept interfaces, return concrete types.

Next: Lab: a word-frequency tool.
