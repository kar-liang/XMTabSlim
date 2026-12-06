#
#  XMTabSlim — 喜马拉雅底栏精简插件
#  make 只出 dylib，给注入 IPA 用（不打包 deb）
#
TARGET = iphone:clang:latest:15.0
ARCHS = arm64

export DEBUG = 0
INSTALL_TARGET_PROCESSES = ting

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XMTabSlim
PACKAGE_VERSION = 1.0

XMTabSlim_FILES = XMTabSlim.xm
XMTabSlim_CFLAGS = -fobjc-arc -w
XMTabSlim_STRIP_FLAGS = -x
XMTabSlim_FRAMEWORKS = UIKit
XMTabSlim_LDFLAGS = -Wl,-install_name,@rpath/XMTabSlim.dylib
XMTabSlim_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk

after-all::
ifeq ($(THEOS_PACKAGE_SCHEME),)
	@mkdir -p packages
	@cp $(THEOS_OBJ_DIR)/$(TWEAK_NAME).dylib packages/$(TWEAK_NAME)-$(PACKAGE_VERSION).dylib
	@echo "==> packages/$(TWEAK_NAME)-$(PACKAGE_VERSION).dylib"
endif

clean::
	@rm -rf .theos packages
