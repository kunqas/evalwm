# tinyrwm

A tiny [river](https://codeberg.org/river/river/) window manager, implemented in
various languages.

This project aims to help people quickly get started with their own river window
manager by following an example in their language of choice.

Contributions adding examples in new languages are very welcome!

All tinyrwm implementations should:

- Implement the same tiny feature set
- Be written in the style most idiomatic to their language
- Use the standard build/packaging approach for the given langague ecosystem
- Be released under the Zero-Clause BSD licence

Happy hacking!

## Tiny feature set

The feature set of tinyrwm implementations is:

Keyboard bindings:

- `Super+Enter`: spawn the [foot](https://codeberg.org/dnkl/foot) terminal
- `Super+q`: Kill the focused window
- `Super+Left`/`Super+Right`: cycle focus between windows

Pointer bindings:

- `Super+Left Click`: Interactive move
- `Super+Right Click`: Interactive resize
