include $(sort $(wildcard $(BR2_EXTERNAL_RPI3_UBOOT_PATH)/package/*/*.mk))

# FIT signature: add the public key to U-Boot's control device tree and
# reassemble u-boot.bin, before it is installed and packed into the TF-A FIP.
ifeq ($(BR2_RPI3_FIT_SIGNING),y)
export RPI3_FIT_KEY_DIR = $(call qstrip,$(BR2_RPI3_FIT_KEY_DIR))

define RPI3_FIT_UBOOT_ADD_KEY
	@test -f $(RPI3_FIT_KEY_DIR)/fit.crt || \
		{ echo "No $(RPI3_FIT_KEY_DIR)/fit.crt, see board/rpi3bp-optee-fit/gen-key.sh" >&2; exit 1; }
	cp $(@D)/dts/dt.dtb $(@D)/u-boot.dtb
	$(@D)/tools/fdt_add_pubkey -a sha256,rsa2048 -k $(RPI3_FIT_KEY_DIR) \
		-n fit -r conf $(@D)/u-boot.dtb
	cat $(@D)/u-boot-nodtb.bin $(@D)/u-boot.dtb > $(@D)/u-boot.bin
endef
UBOOT_POST_BUILD_HOOKS += RPI3_FIT_UBOOT_ADD_KEY

define RPI3_FIT_UBOOT_INSTALL_KEY_DTB
	cp $(@D)/u-boot.dtb $(BINARIES_DIR)/u-boot-pubkey.dtb
endef
UBOOT_POST_INSTALL_IMAGES_HOOKS += RPI3_FIT_UBOOT_INSTALL_KEY_DTB
endif
