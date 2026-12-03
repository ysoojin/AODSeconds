ARCHS = arm64e
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = AODSecondsSettings
AODSecondsSettings_FILES = RootListController.m
AODSecondsSettings_FRAMEWORKS = UIKit
AODSecondsSettings_LDFLAGS += -Wl,-undefined,dynamic_lookup
AODSecondsSettings_INSTALL_PATH = /Library/PreferenceBundles
AODSecondsSettings_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/bundle.mk
