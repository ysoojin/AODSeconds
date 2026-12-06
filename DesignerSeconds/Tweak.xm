#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <math.h>
#import <mach-o/dyld.h>

static NSTimer *refreshTimer;
static NSDate *renderDate;
static NSTimeInterval lastSecond=-1;
static BOOL refreshing=NO, dateHookInstalled=NO, frameHookInstalled=NO;
static BOOL secondsHookInstalled=NO, labelHooksInstalled=NO;
static BOOL flipbookActive=NO, ownScheduler=NO;
static NSTimeInterval lastFrameSecond=-1;
static NSDateFormatter *frameFormatter;
static __weak UIViewController *activeCover;
static NSMapTable *secondsLabels;
static __weak id lastDesignerController;
static NSString *const settingsPath=@"/var/mobile/Media/DesignerSeconds-settings.plist";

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
static BOOL hasSeconds(id element) {
    if(![element isKindOfClass:[NSDictionary class]]) return NO;
    return [[element description] rangeOfString:@"[seconds]" options:NSCaseInsensitiveSearch].location!=NSNotFound;
}
static void rememberLabel(id controller,id view,id element,BOOL attributed) {
    if(![NSThread isMainThread] || ![view isKindOfClass:[UILabel class]] || !hasSeconds(element)) return;
    lastDesignerController=controller;
    if(!secondsLabels) secondsLabels=[NSMapTable weakToStrongObjectsMapTable];
    [secondsLabels setObject:@{@"element":element,@"attributed":@(attributed)} forKey:view];
}
%group DesignerLabels
%hook DesignerController
- (void)updateUILabelEverySecond:(id)view withElementDict:(id)element {
    %orig;
    if(!refreshing) rememberLabel(self,view,element,NO);
}
- (void)updateDataAttrEverySecond:(id)view withElementDict:(id)element {
    %orig;
    if(!refreshing) rememberLabel(self,view,element,YES);
}
%end
%end
%group DesignerSecondsDate
%hook DesignerDates
+ (id)seconds {
    if(![NSThread isMainThread] || !renderDate) return %orig;
    NSInteger sec=[[NSCalendar currentCalendar] component:NSCalendarUnitSecond fromDate:renderDate];
    return [NSString stringWithFormat:@"%02ld",(long)sec];
}
%end
%end
static void refresh(NSDate *date, BOOL frame) {
    if(refreshing || ![NSThread isMainThread] || (!dateHookInstalled && !secondsHookInstalled) || !date) return;
    refreshing=YES;
    NSDate *previous=renderDate;
    @try {
        if(!frame && (flipbookActive || !lockedIfKnown() || [UIScreen mainScreen].brightness<=0.0 || [NSProcessInfo processInfo].thermalState>=NSProcessInfoThermalStateSerious)) return;
        id controller=getObject((id)objc_getClass("DesignerController"),sel_registerName("sharedInstance"));
        if(!controller) controller=lastDesignerController;
        if(!controller) return;
        id entries=getObject(controller,sel_registerName("updateEverySecondArray"));
        if(![entries isKindOfClass:[NSArray class]]) entries=@[];
        id root=getObject(controller,sel_registerName("designerView"));
        id home=getObject(controller,sel_registerName("designerViewSB"));
        renderDate=date;
        NSMutableSet *seen=[NSMutableSet set];
        for(id entry in [entries copy]) {
            if(![entry isKindOfClass:[NSDictionary class]]) continue;
            id view=entry[@"itemView"], element=entry[@"elementDict"];
            if(![element isKindOfClass:[NSDictionary class]] || ![view isKindOfClass:[UILabel class]]) continue;
            if(!belongsToLockView(view,root,home,frame) && !(frame && [view isKindOfClass:[UILabel class]] && [view window] && lockedIfKnown() && !([home isKindOfClass:[UIView class]] && [view isDescendantOfView:home]))) continue;
            if(!hasSeconds(element)) continue;
            SEL method=[entry[@"isDataAttr"] isEqual:@"dataAttr"] ? sel_registerName("updateDataAttrEverySecond:withElementDict:") : sel_registerName("updateUILabelEverySecond:withElementDict:");
            if(!signature(object_getClass(controller),method,"v32@0:8@16@24")) continue;
            ((void(*)(id,SEL,id,id))objc_msgSend)(controller,method,view,element);
            [seen addObject:view];
            rememberLabel(controller,view,element,[entry[@"isDataAttr"] isEqual:@"dataAttr"]);
        }
        if(frame || !flipbookActive) {
            id creator=getObject(controller,sel_registerName("designerViewCreator"));
            id animated=getObject(controller,sel_registerName("designerAnimatingView"));
            for(UILabel *view in [[secondsLabels keyEnumerator] allObjects]) {
                if([seen containsObject:view]) continue;
                if([home isKindOfClass:[UIView class]] && (view==home || [view isDescendantOfView:home])) continue;
                if([creator isKindOfClass:[UIView class]] && (view==creator || [view isDescendantOfView:creator])) continue;
                BOOL inRoot=([root isKindOfClass:[UIView class]] && [view isDescendantOfView:root]) || ([animated isKindOfClass:[UIView class]] && [view isDescendantOfView:animated]);
                if(!inRoot && (!view.window || !lockedIfKnown() || !activeCover.isViewLoaded || ![view isDescendantOfView:activeCover.view])) continue;
                if(!frame && !belongsToLockView(view,inRoot?nil:activeCover.view,home,NO)) continue;
                NSDictionary *item=[secondsLabels objectForKey:view];
                id element=item[@"element"];
                if(!element) continue;
                SEL method=[item[@"attributed"] boolValue]?sel_registerName("updateDataAttrEverySecond:withElementDict:"):sel_registerName("updateUILabelEverySecond:withElementDict:");
                if(!signature(object_getClass(controller),method,"v32@0:8@16@24")) continue;
                ((void(*)(id,SEL,id,id))objc_msgSend)(controller,method,view,element);
            }
        }
    } @catch(NSException *e) {
        (void)e;
    } @finally { renderDate=previous; refreshing=NO; }
}

%group DesignerDate
%hook DesignerDates
+ (id)getDateStringWithFormat:(id)format {
    if(![NSThread isMainThread] || !renderDate || ![format isKindOfClass:[NSString class]]) return %orig;
    if(!frameFormatter){frameFormatter=[NSDateFormatter new];frameFormatter.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];}
    if(![frameFormatter.dateFormat isEqualToString:format])frameFormatter.dateFormat=format;
    NSString *value=[frameFormatter stringFromDate:renderDate];
    return value ?: %orig;
}
%end
%end

// Independent scheduling; no stock clock text or font hooks.
static thread_local unsigned timelineDepth=0;
static char designerTimelineTag, designerDateTag;
static BOOL otherSchedulerActive(void){
    BOOL loaded=NO;
    for(uint32_t i=0;i<_dyld_image_count();i++){
        const char *p=_dyld_get_image_name(i);
        if(p && strstr(p,"/AODSeconds.dylib")){loaded=YES;break;}
    }
    if(!loaded)return NO;
    // AODSeconds >= 0.4.13 reads the same preference before installing any hooks.
    // Both tweaks sample their settings at SpringBoard launch; respring to switch.
    NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Media/AODSeconds-settings.plist"];
    id enabled=prefs[@"Enabled"];
    return [enabled respondsToSelector:@selector(boolValue)] ? [enabled boolValue] : YES;
}
static BOOL wantsFrames(void){
    return ownScheduler && objc_getClass("DesignerController") && objc_getClass("DesignerDates") && [NSProcessInfo processInfo].thermalState<NSProcessInfoThermalStateSerious;
}
%group DesignerFrequency
%hook BLSAlwaysOnFrequencyPerMinuteTimeline
- (id)initWithPerMinuteUpdateFrequency:(long long)frequency identifier:(id)identifier configure:(id)configure {
    BOOL change=timelineDepth && (frequency==1 || frequency==4) && wantsFrames();
    id result=%orig(change?60:frequency,identifier,configure);
    if(change && result)objc_setAssociatedObject(result,&designerTimelineTag,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}
- (long long)requestedFidelityForStartEntryInDateInterval:(id)interval withPreviousEntry:(id)previous {
    long long result=%orig;
    if(result==1 && [objc_getAssociatedObject(self,&designerTimelineTag) boolValue] && wantsFrames())return 2;
    return result;
}
%end
%end
%group DesignerTimeline
%hook SBFLockScreenDateViewController
- (id)_timelinesForDateInterval:(id)interval {
    ++timelineDepth;
    id result=nil;
    @try { result=%orig; } @finally { --timelineDepth; }
    if(wantsFrames() && [result isKindOfClass:[NSArray class]] && [result count]==1){
        id t=[result firstObject];
        if(object_getClass(t)==objc_getClass("BLSAlwaysOnFrequencyPerMinuteTimeline")){
            Ivar iv=class_getInstanceVariable(object_getClass(t),"_frequencyPerMinute");
            if(iv && strcmp(ivar_getTypeEncoding(iv),"q")==0){
                ptrdiff_t off=ivar_getOffset(iv);
                if(off>=0 && (size_t)off+sizeof(long long)<=class_getInstanceSize(object_getClass(t))){
                    unsigned char *bytes=(unsigned char *)(__bridge void *)t;
                    long long old=0;memcpy(&old,bytes+off,sizeof(old));
                    if(old==1 || old==4){long long n=60;memcpy(bytes+off,&n,sizeof(n));old=n;}
                    if(old==60)objc_setAssociatedObject(t,&designerTimelineTag,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
    }
    return result;
}
%end
%end
static long long fidelityOf(id value,SEL sel){
    if(!value || !signature(object_getClass(value),sel,"q16@0:8"))return -1;
    return ((long long(*)(id,SEL))objc_msgSend)(value,sel);
}
%group DesignerFrameFidelity
%hook BLSAlwaysOnFrameSpecifier
- (void)setGrantedFidelity:(long long)fidelity {
    id interval=getObject(self,sel_registerName("presentationInterval"));
    if(wantsFrames() && fidelity==1 && fidelityOf(self,sel_registerName("requestedFidelity"))==2 && [interval isKindOfClass:[NSDateInterval class]] && [(NSDateInterval *)interval duration]>0 && [(NSDateInterval *)interval duration]<=1.01){
        %orig(2);return;
    }
    %orig;
}
%end
%end
%group DesignerDatesModel
%hook BLSHEnvironmentDatesModel
- (void)registerSpecifiers:(id)specifiers forDateInterval:(id)interval {
    if(wantsFrames() && [specifiers isKindOfClass:[NSArray class]] && [specifiers count]>=30 && [interval isKindOfClass:[NSDateInterval class]]){
        NSDate *previous=nil;NSUInteger consecutive=0;
        for(id entry in specifiers){
            id date=getObject(entry,sel_registerName("date"));
            if([date isKindOfClass:[NSDate class]]){
                if(previous && fabs([date timeIntervalSinceDate:previous]-1.0)<0.02)++consecutive;
                previous=date;
            }
        }
        if(consecutive>=20 && consecutive>=[specifiers count]/2){
            for(id entry in specifiers)if(fidelityOf(entry,sel_registerName("fidelity"))==2)objc_setAssociatedObject(entry,&designerDateTag,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    %orig;
}
%end
%end
%group DesignerBudget
%hook BLSHInactiveBudgetPolicy
- (id)validateAndChargeFutureSpecifier:(id)specifier nextSpecifier:(id)next forEnvironment:(id)environment {
    if(wantsFrames() && [objc_getAssociatedObject(specifier,&designerDateTag) boolValue] && fidelityOf(specifier,sel_registerName("fidelity"))==2 && [NSStringFromClass([environment class]) isEqualToString:@"BLSHBacklightFBSceneHostEnvironment"])return specifier;
    return %orig;
}
%end
%end
%group DesignerEngine
%hook BLSHAlwaysOnPresentationEngine
- (void)startFlipbookAndEnsureCurrent {
    flipbookActive=YES;lastFrameSecond=-1;
    %orig;
}
- (void)startLiveUpdates {
    %orig;
    flipbookActive=NO;lastFrameSecond=-1;
}
%end
%end
%group AODFrame
%hook CSCoverSheetViewControllerBase
- (void)_updateWithFrameSpecifier:(id)specifier {
    id interval=getObject(specifier,sel_registerName("presentationInterval"));
    NSDate *date=[interval isKindOfClass:[NSDateInterval class]]?[(NSDateInterval *)interval startDate]:nil;
    NSTimeInterval offset=[date timeIntervalSinceNow];
    if(![NSThread isMainThread] || !date || offset<=-60 || offset>=610){%orig;return;}
    activeCover=(UIViewController *)self;
    NSDate *previous=renderDate;renderDate=date;
    @try {
        %orig;
        NSTimeInterval sec=floor(date.timeIntervalSince1970);
        if(sec!=lastFrameSecond){
            lastFrameSecond=sec;
            @autoreleasepool { refresh(date,YES); }
        }
    } @finally {renderDate=previous;}
}
%end
%end
%group DesignerCover
%hook CSCoverSheetViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    activeCover=(UIViewController *)self;lastFrameSecond=-1;
}
- (void)viewDidDisappear:(BOOL)animated {
    if(activeCover==(UIViewController *)self)activeCover=nil;
    %orig;
}
%end
%end

static void installHooks(void) {
    if(!secondsHookInstalled) {
        Class dates=objc_getClass("DesignerDates");
        if(signature(object_getClass(dates),sel_registerName("seconds"),"@16@0:8")) {
            %init(DesignerSecondsDate,DesignerDates=dates);
            secondsHookInstalled=YES;
        }
    }
    if(!labelHooksInstalled) {
        Class controller=objc_getClass("DesignerController");
        if(signature(controller,sel_registerName("updateUILabelEverySecond:withElementDict:"),"v32@0:8@16@24") && signature(controller,sel_registerName("updateDataAttrEverySecond:withElementDict:"),"v32@0:8@16@24")) {
            %init(DesignerLabels,DesignerController=controller);
            labelHooksInstalled=YES;
        }
    }
    if(!dateHookInstalled) {
        Class dates=objc_getClass("DesignerDates");
        if(signature(object_getClass(dates),sel_registerName("getDateStringWithFormat:"),"@24@0:8@16")) {
            %init(DesignerDate,DesignerDates=dates);
            dateHookInstalled=YES;
        }
    }
    if(!frameHookInstalled) {
        Class clock=objc_getClass("CSCoverSheetViewControllerBase");
        if(signature(clock,sel_registerName("_updateWithFrameSpecifier:"),"v24@0:8@16")) {
            %init(AODFrame,CSCoverSheetViewControllerBase=clock);
            frameHookInstalled=YES;
        }
    }
}
static void installScheduler(void){
    ownScheduler=!otherSchedulerActive();
    Class engine=objc_getClass("BLSHAlwaysOnPresentationEngine");
    if(signature(engine,sel_registerName("startFlipbookAndEnsureCurrent"),"v16@0:8") && signature(engine,sel_registerName("startLiveUpdates"),"v16@0:8")){
        %init(DesignerEngine,BLSHAlwaysOnPresentationEngine=engine);
    }
    Class cover=objc_getClass("CSCoverSheetViewController");
    if(signature(cover,@selector(viewDidAppear:),"v20@0:8B16") && signature(cover,@selector(viewDidDisappear:),"v20@0:8B16")){
        %init(DesignerCover,CSCoverSheetViewController=cover);
    }
    if(!ownScheduler)return;
    Class t=objc_getClass("BLSAlwaysOnFrequencyPerMinuteTimeline");
    Class c=objc_getClass("SBFLockScreenDateViewController");
    if(signature(t,sel_registerName("initWithPerMinuteUpdateFrequency:identifier:configure:"),"@40@0:8q16@24@?32") && signature(t,sel_registerName("requestedFidelityForStartEntryInDateInterval:withPreviousEntry:"),"q32@0:8@16@24")){
        %init(DesignerFrequency,BLSAlwaysOnFrequencyPerMinuteTimeline=t);
    }
    if(signature(c,sel_registerName("_timelinesForDateInterval:"),"@24@0:8@16")){
        %init(DesignerTimeline,SBFLockScreenDateViewController=c);
    }
    Class frame=objc_getClass("BLSAlwaysOnFrameSpecifier");
    if(signature(frame,sel_registerName("setGrantedFidelity:"),"v24@0:8q16")){
        %init(DesignerFrameFidelity,BLSAlwaysOnFrameSpecifier=frame);
    }
    Class model=objc_getClass("BLSHEnvironmentDatesModel");
    if(signature(model,sel_registerName("registerSpecifiers:forDateInterval:"),"v32@0:8@16@24")){
        %init(DesignerDatesModel,BLSHEnvironmentDatesModel=model);
    }
    Class policy=objc_getClass("BLSHInactiveBudgetPolicy");
    if(signature(policy,sel_registerName("validateAndChargeFutureSpecifier:nextSpecifier:forEnvironment:"),"@40@0:8@16@24@32")){
        %init(DesignerBudget,BLSHInactiveBudgetPolicy=policy);
    }
}
%ctor {
    @autoreleasepool {
        NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:settingsPath];
        if(prefs[@"Enabled"] && ![prefs[@"Enabled"] boolValue]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            installHooks();
            installScheduler();
            refreshTimer=[NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){
                (void)timer;
                NSDate *date=[NSDate date];
                NSTimeInterval sec=floor([date timeIntervalSince1970]);
                if(sec==lastSecond) return;
                lastSecond=sec;
                if(!dateHookInstalled || !secondsHookInstalled || !labelHooksInstalled || !frameHookInstalled) installHooks();
                @autoreleasepool { refresh(date,NO); }
            }];
            refreshTimer.tolerance=0.025;
            [[NSRunLoop mainRunLoop] addTimer:refreshTimer forMode:NSRunLoopCommonModes];
        });
    }
}
