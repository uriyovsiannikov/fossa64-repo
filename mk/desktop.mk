# Applications share the Xfce build SDK, never the desktop package payload.
define desktop_app
$(ARCHIVES)/$(1)-$(2).spkg: $(XFCE_DIR)/core.ready $(BUILD_DIR)/pkg/pkg-build \
             mk/desktop.mk scripts/desktop-app.py ports/$(1)/Makefile \
             $$$$(if $$$$(wildcard $$$$@),$$$$(if $$$$(shell find ports/$(1) -newer "$$$$@" -print -quit),xfce-source-changed))
	python3 -B scripts/desktop-app.py $(1) $(2)
	$(BUILD_DIR)/pkg/pkg-build $(1) $(2) $(BUILD_DIR)/$(1)/stage $$@ '$(3) (requires xfce)'
endef
$(eval $(call desktop_app,galculator,2.1.4,Scientific calculator))
$(eval $(call desktop_app,xarchiver,0.5.4.26,Archive manager with 7-Zip))
$(eval $(call desktop_app,ristretto,0.13.4,Image viewer))
$(eval $(call desktop_app,mousepad,0.6.3,Text editor with syntax highlighting))
