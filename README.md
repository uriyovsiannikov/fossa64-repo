# Fossa64 packages

This repository holds Fossa64 ports, the `.spkg` archive builder, a host
client, the repository server and the publishing tools. The OS supplies
the target runtime, TLS sources and the archive parser shared with its
native `pkg` client. The base OS builds independently of the ports tree.

## Set up

Place this checkout next to a [Fossa64 source tree](https://github.com/uriyovsiannikov/fossa64)
named `fossa64`. To use a different location, add a line to the untracked
`local.mk` in this directory.

```make
FOSSA64_SRC ?= /absolute/path/to/fossa64
```

You can also pass `FOSSA64_SRC` on the make command line. Relative paths
are resolved from the package repository root.

Use the Linux x86_64 build environment described in the OS README. Ports
can require additional tools such as Autoconf, Automake, libtool, CMake,
Meson, Ninja, pkg-config, curl, a C++ compiler and a JDK with `--release 8`
support. Some ports download pinned dependencies at build time.

## Build

```sh
make list
make tools
make hello
make fetch
make -C ports/nano
```

- `ports/<name>/` contains the recipe and source files.
- `builders/` and `mk/` contain shared build rules.
- `build/pkg/` contains `pkg-build`, `pkg-host`, `pkg-server` and staging trees.
- `repo/_pkges/` contains the finished archives. Keep one version per package
  when serving this directory.
- The target sysroot, ncurses and target TLS libraries are built in the OS
  checkout. The Weston port packages the desktop staged by the OS.

`make openssh` produces `openssh-client`. The `os-kernel` port requires
the private release signing key. The Minecraft recipe also expects four
support JARs in `build/minecraft-package-input/`, listed in `mk/ports.mk`.

To add a port, run `make pkg-new NAME=example VERSION=1.0`. Edit
`ports/example/build.sh` to populate the supplied staging directory,
then run `make example`. Archive paths belong under `usr/` or `opt/`.

## Test locally

The host client can install an archive into a disposable directory.

```sh
make tools hello
root=$(mktemp -d)
build/pkg/pkg-host -r "$root" add "$PWD/repo/_pkges/hello-1.0.0.spkg"
build/pkg/pkg-host -r "$root" list -i
build/pkg/pkg-host -r "$root" remove hello
```

For a local HTTP index preview, run the following command and open
`http://127.0.0.1:8080/index`.

```sh
build/pkg/pkg-server --repo repo --bind 127.0.0.1 --port 8080
```

The package client requires HTTPS. For direct TLS, pass `--cert chain.pem`
and `--key key.pem` to the server. With a private CA, set `SSL_CERT_FILE`
for the host client or build the guest image with `PKG_CA_CERT`.

## Publishing

`make pkg-publish PKGS="fetch nano"` builds selected ports and uploads their
archives over SSH. Omitting `PKGS` selects all local archives. Review the
selection and distribution terms first. Deployment settings are
`PKG_PUBLISH_HOST`, `PKG_PUBLISH_KEY` and `PKG_PUBLISH_URL`. Keep private
keys outside the checkout.

The [BSD 2-Clause license](LICENSE) covers Fossa64 code. Third-party
sources and data retain their respective licenses.
