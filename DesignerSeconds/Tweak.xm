#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <math.h>

static NSTimer *refreshTimer;
static NSDate *renderDate;
static NSTimeInterval lastSecond=-1;
static BOOL refreshing=NO, dateHookInstalled=NO, frameHookInstalled=NO;
static NSUInteger liveCalls=0, frameCalls=0, formatCalls=0, misses=0, errors=0;
static NSString *const settingsPath=@"/var/mobile/Media/DesignerSeconds-settings.plist";
static NSString *const logPath=@"/var/mobile/Media/DesignerSeconds-diagnostic.txt";

static void logLine(NSString *line) {
    @try {
        NSString *s=[NSString stringWithFormat:@"%@ %@\n",[NSDate date],line];
        NSFileHandle *f=[NSFileHandle fileHandleForWritingAtPath:logPath];
        if(f) { [f seekToEndOfFile]; [f writeData:[s dataUsingEncoding:NSUTF8StringEncoding]]; [f closeFile]; }
        else [s writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    } @catch(NSException *e) { (void)e; }
}
static BOOL signature(Class cls, SEL sel, const char *type) {
    Method m=cls?class_getInstanceMethod(cls,sel):NULL;
    return m && strcmp(method_getTypeEncoding(m),type)==0;
}
static id getObject(id obj, SEL sel) {
    if(!obj || !signature(object_getClass(obj),sel,"@16@0:8")) return nil;
    return ((id(*)(id,SEL))objc_msgSend)(obj,sel);
}
static BOOL lockedIfKnown(void) {
    id manager=getObject((id)objc_getClass("SBLockScreenManager"),sel_registerName("sharedInstance"));
    SEL sel=sel_registerName("isUILocked");
    Class cls=object_getClass(manager);
    if(signature(cls,sel,"B16@0:8") || signature(cls,sel,"c16@0:8")) return ((BOOL(*)(id,SEL))objc_msgSend)(manager,sel);
    return YES;
}
static BOOL belongsToLockView(UIView *view, id root, id home, BOOL frame) {
    if(![view isKindOfClass:[UIView class]]) return NO;
    if([home isKindOfClass:[UIView class]] && (view==home || [view isDescendantOfView:home])) return NO;
    if([root isKindOfClass:[UIView class]] && view!=root && ![view isDescendantOfView:root]) return NO;
    if(!frame) {
        if(!view.window) return NO;
        for(UIView *v=view;v;v=v.superview) if(v.hidden || v.alpha<0.01) return NO;
    } else if(!view.window && ![root isKindOfClass:[UIView class]]) return NO;
    return YES;
}
static void refresh(NSDate *date, BOOL frame) {
    if(refreshing || ![NSThread isMainThread] || !dateHookInstalled || !date) return;
    refreshing=YES;
    NSDate *previous=renderDate;
    @try {
        if(!frame && (!lockedIfKnown() || [UIScreen mainScreen].brightness<=0.0 || [NSProcessInfo processInfo].thermalState>=NSProcessInfoThermalStateSerious)) return;
        id controller=getObject((id)objc_getClass("DesignerController"),sel_registerName("sharedInstance"));
        id entries=getObject(controller,sel_registerName("updateEverySecondArray"));
        if(![entries isKindOfClass:[NSArray class]]) return;
        id root=getObject(controller,sel_registerName("designerView"));
        id home=getObject(controller,sel_registerName("designerViewSB"));
        renderDate=date;
        NSUInteger updated=0;
        for(id entry in [entries copy]) {
            if(![entry isKindOfClass:[NSDictionary class]]) continue;
            id view=entry[@"itemView"], element=entry[@"elementDict"];
            if(![element isKindOfClass:[NSDictionary class]] || ![element[@"type"] isEqual:@"UILabel"]) continue;
            if(!belongsToLockView(view,root,home,frame)) continue;
            if([[element description] rangeOfString:@"seconds" options:NSCaseInsensitiveSearch].location==NSNotFound) continue;
            SEL method=[entry[@"isDataAttr"] isEqual:@"dataAttr"] ? sel_registerName("updateDataAttrEverySecond:withElementDict:") : sel_registerName("updateUILabelEverySecond:withElementDict:");
            if(!signature(object_getClass(controller),method,"v32@0:8@16@24")) continue;
            ((void(*)(id,SEL,id,id))objc_msgSend)(controller,method,view,element);
            ++updated;
        }
        if(updated) {
            NSUInteger n=frame?++frameCalls:++liveCalls;
            if(n<=8 || n%120==0) logLine([NSString stringWithFormat:@"%@ date=%@ calls=%lu labels=%lu",frame?@"AOD FRAME":@"LIVE",date,(unsigned long)n,(unsigned long)updated]);
        } else if(++misses<=10) logLine([NSString stringWithFormat:@"No eligible seconds label (%@), entries=%lu",frame?@"frame":@"live",(unsigned long)[entries count]]);
    } @catch(NSException *e) {
        if(++errors<=8) logLine([NSString stringWithFormat:@"Refresh exception: %@",e.name]);
    } @finally { renderDate=previous; refreshing=NO; }
}

%group DesignerDate
%hook DesignerDates
+ (id)getDateStringWithFormat:(id)format {
    if(![NSThread isMainThread] || !renderDate || ![format isKindOfClass:[NSString class]]) return %orig;
    NSDateFormatter *formatter=[NSDateFormatter new];
    formatter.dateFormat=format;
    formatter.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    NSString *value=[formatter stringFromDate:renderDate];
    if(++formatCalls<=8 || formatCalls%120==0) logLine([NSString stringWithFormat:@"FORMAT %@ date=%@ value=%@",format,renderDate,value]);
    return value ?: %orig;
}
%end
%end

%group AODFrame
%hook SBFLockScreenDateViewController
- (void)_updateWithFrameSpecifier:(id)specifier {
    %orig;
    if(![NSThread isMainThread] || !specifier) return;
    id interval=getObject(specifier,sel_registerName("presentationInterval"));
    if(![interval isKindOfClass:[NSDateInterval class]]) return;
    NSDate *date=[(NSDateInterval *)interval startDate];
    NSTimeInterval offset=[date timeIntervalSinceNow];
    if(date && offset>-60 && offset<610) refresh(date,YES);
}
%end
%end

static void installHooks(void) {
    if(!dateHookInstalled) {
        Class dates=objc_getClass("DesignerDates");
        if(signature(object_getClass(dates),sel_registerName("getDateStringWithFormat:"),"@24@0:8@16")) {
            %init(DesignerDate,DesignerDates=dates);
            dateHookInstalled=YES;
            logLine(@"DesignerDates format hook installed");
        }
    }
    if(!frameHookInstalled) {
        Class clock=objc_getClass("SBFLockScreenDateViewController");
        if(signature(clock,sel_registerName("_updateWithFrameSpecifier:"),"v24@0:8@16")) {
            %init(AODFrame,SBFLockScreenDateViewController=clock);
            frameHookInstalled=YES;
            logLine(@"AOD frame hook installed");
        }
    }
}
%ctor {
    @autoreleasepool {
        NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:settingsPath];
        if(prefs[@"Enabled"] && ![prefs[@"Enabled"] boolValue]) return;
        [@"DesignerSeconds 0.1.1 - AOD frame date integration\n" writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            installHooks();
            refreshTimer=[NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer){
                (void)timer;
                NSDate *date=[NSDate date];
                NSTimeInterval sec=floor([date timeIntervalSince1970]);
                if(sec==lastSecond) return;
                lastSecond=sec;
                if(!dateHookInstalled || !frameHookInstalled) installHooks();
                refresh(date,NO);
            }];
            refreshTimer.tolerance=0.025;
            [[NSRunLoop mainRunLoop] addTimer:refreshTimer forMode:NSRunLoopCommonModes];
            logLine(@"Live refresh timer installed");
        });
    }
}
