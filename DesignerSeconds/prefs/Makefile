ARCHS = arm64e
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = DesignerSecondsPrefs
DesignerSecondsPrefs_FILES = RootListController.m
DesignerSecondsPrefs_FRAMEWORKS = UIKit
DesignerSecondsPrefs_LDFLAGS += -Wl,-undefined,dynamic_lookup
DesignerSecondsPrefs_INSTALL_PATH = /Library/PreferenceBundles
DesignerSecondsPrefs_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/bundle.mk
