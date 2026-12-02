#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
@interface DesignerSecondsRootListController : PSListController
@end
@implementation DesignerSecondsRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Media/DesignerSeconds-settings.plist"];
    return prefs[@"Enabled"] ?: @YES;
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [@{@"Enabled":@([value boolValue])} writeToFile:@"/var/mobile/Media/DesignerSeconds-settings.plist" atomically:YES];
}
@end
