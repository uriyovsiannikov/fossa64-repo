# Fossa64 packages

Ports, tools and a package server for [Fossa64](https://github.com/uriyovsiannikov/fossa64).

On Linux x86_64, place the OS checkout at `../fossa64` or set
`FOSSA64_SRC = /absolute/path/to/fossa64` in `local.mk`.

```sh
make list         # available ports
make tools        # build the host tools
make nano         # build one package
make xfce         # build xfce-runtime and xfce
make run-xfce     # boot a disposable desktop in QEMU
```

Recipes live in `ports/`. Archives go to `repo/_pkges/` and host tools to
`build/pkg/`. Install `xfce-runtime` before `xfce`, then run `startxfce4`.

Fossa64 code uses the [BSD 2-Clause license](LICENSE).
Third-party components retain their own licenses.
