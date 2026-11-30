"""Deterministic Xcode project generation; run from repository root."""
from pathlib import Path
import hashlib
import re

version = Path("VERSION").read_text().strip()
assert re.fullmatch(r"\d+\.\d+\.\d+-alpha\.\d+", version), "Invalid release version"
apple_version = version.split("-")[0]

def uid(s): return hashlib.sha1(s.encode()).hexdigest()[:24].upper()
objects=[]
def obj(key, body):
    i=uid(key); objects.append(f'{i} = {{ {body} }};'); return i
sources=sorted(Path('BlurCheck').rglob('*.swift'))
tests=sorted(Path('BlurCheckTests').glob('*.swift'))
refs={}
builds={}
for p in sources+tests:
    refs[str(p)]=obj(str(p),f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{p}"; sourceTree = SOURCE_ROOT;')
    builds[str(p)]=obj('build'+str(p),f'isa = PBXBuildFile; fileRef = {refs[str(p)]};')
app=obj('product','isa = PBXFileReference; explicitFileType = wrapper.application; path = BlurCheck.app; sourceTree = BUILT_PRODUCTS_DIR;')
testprod=obj('testproduct','isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = BlurCheckTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
products=obj('products',f'isa = PBXGroup; name = Products; children = ({app}, {testprod}); sourceTree = "<group>";')
manifest = Path('BlurCheck/App/PrivacyInfo.xcprivacy')
manifest_ref = obj('privacyref', 'isa = PBXFileReference; lastKnownFileType = text.xml; path = "BlurCheck/App/PrivacyInfo.xcprivacy"; sourceTree = SOURCE_ROOT;')
manifest_build = obj('privacybuild', f'isa = PBXBuildFile; fileRef = {manifest_ref};')
refs[str(manifest)] = manifest_ref

def group(directory):
    children = []
    for child in sorted(directory.iterdir()):
        if child.is_dir():
            children.append(group(child))
        elif str(child) in refs:
            children.append(refs[str(child)])
    return obj('group:' + str(directory), f'isa = PBXGroup; name = "{directory.name}"; children = (' + ', '.join(children) + '); sourceTree = "<group>";')
root = obj('root', 'isa = PBXGroup; children = (' + ', '.join([group(Path('BlurCheck')), group(Path('BlurCheckTests')), products]) + '); sourceTree = "<group>";')
for name, paths in [('app',sources),('test',tests)]:
    obj(name+'sources','isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ('+', '.join(builds[str(p)] for p in paths)+'); runOnlyForDeploymentPostprocessing = 0;')
    obj(name+'frameworks','isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
    obj(name+'resources','isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (' + (manifest_build if name == 'app' else '') + '); runOnlyForDeploymentPostprocessing = 0;')
for scope in ['project','app','test']:
    configs=[]
    for mode in ['Debug','Release']:
        settings={'IPHONEOS_DEPLOYMENT_TARGET':'17.0','SDKROOT':'iphoneos','SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','SWIFT_STRICT_CONCURRENCY':'complete'}
        if scope=='project': settings.update({'SWIFT_OPTIMIZATION_LEVEL':'"-Onone"' if mode=='Debug' else '"-O"','DEBUG_INFORMATION_FORMAT':'dwarf','ENABLE_TESTABILITY':'YES' if mode=='Debug' else 'NO'})
        else:
            settings.update({'PRODUCT_BUNDLE_IDENTIFIER':'org.blurcheck.app' if scope=='app' else 'org.blurcheck.app.tests','PRODUCT_NAME':'"$(TARGET_NAME)"','GENERATE_INFOPLIST_FILE':'YES','TARGETED_DEVICE_FAMILY':'1','CODE_SIGN_STYLE':'Automatic','SWIFT_EMIT_LOC_STRINGS':'YES','MARKETING_VERSION':apple_version,'CURRENT_PROJECT_VERSION':'1'})
            if scope=='app': settings.update({'INFOPLIST_KEY_UIApplicationSceneManifest_Generation':'YES','INFOPLIST_KEY_UILaunchScreen_Generation':'YES','INFOPLIST_KEY_UISupportedInterfaceOrientations':'"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"','INFOPLIST_KEY_CFBundleDisplayName':'BlurCheck','INFOPLIST_FILE':'BlurCheck/App/Info.plist'})
            else: settings.update({'TEST_HOST':'"$(BUILT_PRODUCTS_DIR)/BlurCheck.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/BlurCheck"','BUNDLE_LOADER':'"$(TEST_HOST)"'})
        configs.append(obj(scope+mode,'isa = XCBuildConfiguration; buildSettings = {'+' '.join(f'{k} = {v};' for k,v in settings.items())+f'}}; name = {mode};'))
    obj(scope+'configs','isa = XCConfigurationList; buildConfigurations = ('+', '.join(configs)+'); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
proxy=obj('proxy',f'isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {uid("apptarget")}; remoteInfo = BlurCheck;')
dep=obj('dependency',f'isa = PBXTargetDependency; target = {uid("apptarget")}; targetProxy = {proxy};')
for name,product,prod,kind in [('app','BlurCheck',app,'application'),('test','BlurCheckTests',testprod,'bundle.unit-test')]:
    obj(name+'target',f'isa = PBXNativeTarget; buildConfigurationList = {uid(name+"configs")}; buildPhases = ({uid(name+"sources")}, {uid(name+"frameworks")}, {uid(name+"resources")}); buildRules = (); dependencies = ({dep if name=="test" else ""}); name = {product}; productName = {product}; productReference = {prod}; productType = "com.apple.product-type.{kind}";')
obj('project',f'isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 1600; }}; buildConfigurationList = {uid("projectconfigs")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = "zh-Hans"; knownRegions = ("zh-Hans", Base); mainGroup = {root}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = ({uid("apptarget")}, {uid("testtarget")});')
Path('BlurCheck.xcodeproj/project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+'\n'.join(objects)+f'\n}}; rootObject = {uid("project")}; }}\n')
Path('BlurCheck.xcodeproj/xcshareddata/xcschemes/BlurCheck.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid('apptarget')}" BuildableName="BlurCheck.app" BlueprintName="BlurCheck" ReferencedContainer="container:BlurCheck.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid('testtarget')}" BuildableName="BlurCheckTests.xctest" BlueprintName="BlurCheckTests" ReferencedContainer="container:BlurCheck.xcodeproj"/></TestableReference></Testables></TestAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid('apptarget')}" BuildableName="BlurCheck.app" BlueprintName="BlurCheck" ReferencedContainer="container:BlurCheck.xcodeproj"/></BuildableProductRunnable></LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"/>
 <AnalyzeAction buildConfiguration="Debug"/>
 <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
