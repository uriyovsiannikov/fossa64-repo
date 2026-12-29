# Loaded alongside the OS Makefile to reuse its boot payload and firmware rules.
XFCE_PORT := $(FOSSA64_REPO)/ports/xfce
XFCE_ISO := $(FOSSA64_REPO)/build/xfce/fossa64-xfce.iso
XFCE_ACCEL ?= $(if $(shell test -r /dev/kvm && test -w /dev/kvm && echo yes),kvm,tcg)
XFCE_CPU = $(if $(filter kvm,$(XFCE_ACCEL)),host,$(QEMU_CPU))

.PHONY: port-xfce-iso port-run-xfce port-xfce-check
port-xfce-iso: $(XFCE_ISO)
$(XFCE_ISO): $(XFCE_ARCHIVES) $(FOSSA64_REPO)/build/pkg/pkg-host \
		$(XFCE_PORT)/image.mk $(XFCE_PORT)/iso.py $(XFCE_PORT)/console.conf \
		$(BUILD_DIR)/populate_root $(RUNTIME_FILES) $(BUILD_DIR)/kernel.elf \
		$(BUILD_DIR)/initramfs.cpio $(BUILD_DIR)/init.elf $(BUILD_DIR)/shell.elf \
		$(COREUTILS_ELFS) $(BUILD_DIR)/coreutils/svctl.elf $(PSC_POLICIES) \
		src/tools/packers/mksilliconfs.py src/limine/BOOTX64.EFI src/limine/limine-uefi-cd.bin
	python3 $(XFCE_PORT)/iso.py "$@" --packages $(XFCE_ARCHIVES) \
		--policies $(PSC_POLICIES) --utilities $(COREUTILS_ELFS)

port-run-xfce: check-ovmf port-xfce-iso
	$(QEMU) -accel $(XFCE_ACCEL) -cpu $(XFCE_CPU) -m 2048 -smp 2 -nic none \
		-drive if=pflash,format=raw,readonly=on,file="$(OVMF_CODE)" \
		-cdrom "$(XFCE_ISO)" -serial stdio

port-xfce-check: check-ovmf port-xfce-iso
	python3 $(XFCE_PORT)/check.py "$(XFCE_ISO)" "$(XFCE_ACCEL)" "$(XFCE_CPU)"
