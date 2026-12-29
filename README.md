# Fossa64 packages

Ports, tools and a package server for [Fossa64](https://github.com/uriyovsiannikov/fossa64).

On Linux x86_64, place the OS checkout at `../fossa64` or set
`FOSSA64_SRC = /absolute/path/to/fossa64` in `local.mk`.

```sh
make list         # available ports
make tools        # build the host tools
make pkg-check    # test local HTTPS installation and upgrades (needs OpenSSL)
make nano         # build one package
make xfce         # build the Xfce desktop package
make run-xfce     # boot a disposable desktop in QEMU
```

Recipes live in `ports/`. Archives go to `repo/_pkges/` and host tools to
`build/pkg/`. Use a current Fossa64 `pkg` for the unified `xfce` archive.
If migrating from the split packages, log out and remove `xfce`, then
`xfce-runtime`. Install `xfce` and run `startxfce4` from the user console.

Fossa64 code uses the [BSD 2-Clause license](LICENSE).
Third-party components retain their own licenses.
