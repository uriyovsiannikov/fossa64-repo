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
make xfce-check xfce-pkg-check  # test the desktop and guest package lifecycle
```

Recipes live in `ports/`. Archives go to `repo/_pkges/` and host tools to
`build/pkg/`. Use a current Fossa64 `pkg` for the unified `xfce` archive.
If migrating from the split packages, log out and remove `xfce`, then
`xfce-runtime`. Install `xfce` and run `startxfce4` from the user console.

The Xfce port builds X.Org, GTK, Xfce and their dependencies from pinned
sources. It includes [elementary-xfce](https://github.com/shimmerproject/elementary-xfce)
as its only icon theme. Use a current filesystem image with 16,384 inodes.
Older images with 4,096 inodes cannot fit the package.

Fossa64 code uses the [BSD 2-Clause license](LICENSE).
Third-party components retain their own licenses.
