"""生成 AOFTrainer.xcodeproj（project.pbxproj + scheme）。
手写 pbxproj 容易漏字段，用固定 UUID 生成，结构可复现。"""

import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def uid(name):
    return hashlib.md5(name.encode("utf-8")).hexdigest()[:24].upper()


SHARED = [
    "Cards.swift",
    "PixelBuffer.swift",
    "Recognizer.swift",
    "Seats.swift",
    "Leak.swift",
    "Opponents.swift",
    "HandTracker.swift",
    "Engine.swift",
    "Strategy.swift",
    "SharedStore.swift",
]

APP_ONLY = ["AppDelegate.swift", "ViewController.swift"]
EXT_ONLY = ["SampleHandler.swift", "PiPOverlay.swift", "ImageBridge.swift"]

APP_T = "AOFTrainer"
EXT_T = "AOFTrainerBroadcast"
APP_BUNDLE = "com.aof.trainer"
EXT_BUNDLE = "com.aof.trainer.broadcast"

IDS = {
    "project": uid("project"),
    "mainGroup": uid("mainGroup"),
    "productsGroup": uid("productsGroup"),
    "sharedGroup": uid("sharedGroup"),
    "appGroup": uid("appGroup"),
    "extGroup": uid("extGroup"),
    "resGroup": uid("resGroup"),
    "appTarget": uid("appTarget"),
    "extTarget": uid("extTarget"),
    "appProduct": uid("appProduct"),
    "extProduct": uid("extProduct"),
    "projCfgList": uid("projCfgList"),
    "appCfgList": uid("appCfgList"),
    "extCfgList": uid("extCfgList"),
    "projDebug": uid("projDebug"),
    "projRelease": uid("projRelease"),
    "appDebug": uid("appDebug"),
    "appRelease": uid("appRelease"),
    "extDebug": uid("extDebug"),
    "extRelease": uid("extRelease"),
    "appSources": uid("appSources"),
    "appFrameworks": uid("appFrameworks"),
    "appResources": uid("appResources"),
    "appEmbed": uid("appEmbed"),
    "extSources": uid("extSources"),
    "extFrameworks": uid("extFrameworks"),
    "extResources": uid("extResources"),
    "dep": uid("dep"),
    "proxy": uid("proxy"),
}


def fileref(key, name, path, ftype):
    return (f'%s /* %s */ = {{isa = PBXFileReference; lastKnownFileType = %s; path = "%s"; sourceTree = "<group>"; }};'
            % (ids_file[key], name, ftype, path))


ids_file = {}
for f in SHARED:
    ids_file[f] = uid("file|" + f)
for f in APP_ONLY:
    ids_file[f] = uid("file|" + f)
for f in EXT_ONLY:
    ids_file[f] = uid("file|" + f)
ids_file["tpl_rank.bin"] = uid("file|tpl_rank.bin")
ids_file["Assets.xcassets"] = uid("file|Assets.xcassets")


def buildfile(target, f):
    return uid("bf|%s|%s" % (target, f))


def indent(s, n=2):
    pad = "\t" * n
    return "\n".join(pad + line for line in s.split("\n"))


out = []
A = out.append

A("// !$*UTF8*$!")
A("{")
A("\tarchiveVersion = 1;")
A("\tclasses = {")
A("\t};")
A("\tobjectVersion = 56;")
A("\tobjects = {")

# ---------------- PBXBuildFile ----------------
A("\n/* Begin PBXBuildFile section */")
for f in SHARED + APP_ONLY:
    A('\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };'
      % (buildfile(APP_T, f), f, ids_file[f], f))
for f in SHARED + EXT_ONLY:
    A('\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };'
      % (buildfile(EXT_T, f), f, ids_file[f], f))
A('\t\t%s /* tpl_rank.bin in Resources */ = {isa = PBXBuildFile; fileRef = %s /* tpl_rank.bin */; };'
  % (buildfile(APP_T, "tpl_rank.bin"), ids_file["tpl_rank.bin"]))
A('\t\t%s /* tpl_rank.bin in Resources */ = {isa = PBXBuildFile; fileRef = %s /* tpl_rank.bin */; };'
  % (buildfile(EXT_T, "tpl_rank.bin"), ids_file["tpl_rank.bin"]))
A('\t\t%s /* Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Assets.xcassets */; };'
  % (buildfile(APP_T, "Assets.xcassets"), ids_file["Assets.xcassets"]))
A('\t\t%s /* AOFTrainerBroadcast.appex in Embed Foundation Extensions */ = {isa = PBXBuildFile; fileRef = %s /* AOFTrainerBroadcast.appex */; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };'
  % (buildfile(APP_T, "appex"), IDS["extProduct"]))
A("/* End PBXBuildFile section */")

# ---------------- PBXContainerItemProxy ----------------
A("\n/* Begin PBXContainerItemProxy section */")
A('\t\t%s /* PBXContainerItemProxy */ = {' % IDS["proxy"])
A("\t\t\tisa = PBXContainerItemProxy;")
A("\t\t\tcontainerPortal = %s /* Project object */;" % IDS["project"])
A("\t\t\tproxyType = 1;")
A("\t\t\tremoteGlobalIDString = %s;" % IDS["extTarget"])
A("\t\t\tremoteInfo = %s;" % EXT_T)
A("\t\t};")
A("/* End PBXContainerItemProxy section */")

# ---------------- PBXCopyFilesBuildPhase ----------------
A("\n/* Begin PBXCopyFilesBuildPhase section */")
A('\t\t%s /* Embed Foundation Extensions */ = {' % IDS["appEmbed"])
A("\t\t\tisa = PBXCopyFilesBuildPhase;")
A("\t\t\tbuildActionMask = 2147483647;")
A('\t\t\tdstPath = "";')
A("\t\t\tdstSubfolderSpec = 13;")
A("\t\t\tfiles = (")
A("\t\t\t\t%s /* AOFTrainerBroadcast.appex in Embed Foundation Extensions */," % buildfile(APP_T, "appex"))
A("\t\t\t);")
A('\t\t\tname = "Embed Foundation Extensions";')
A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
A("\t\t};")
A("/* End PBXCopyFilesBuildPhase section */")

# ---------------- PBXFileReference ----------------
A("\n/* Begin PBXFileReference section */")
for f in SHARED:
    A(fileref(f, f, f, "sourcecode.swift"))
for f in APP_ONLY:
    A(fileref(f, f, f, "sourcecode.swift"))
for f in EXT_ONLY:
    A(fileref(f, f, f, "sourcecode.swift"))
A(fileref("tpl_rank.bin", "tpl_rank.bin", "tpl_rank.bin", "file"))
A(fileref("Assets.xcassets", "Assets.xcassets", "Assets.xcassets", "folder.assetcatalog"))
A('\t\t%s /* AOFTrainer.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = AOFTrainer.app; sourceTree = BUILT_PRODUCTS_DIR; };'
  % IDS["appProduct"])
A('\t\t%s /* AOFTrainerBroadcast.appex */ = {isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = AOFTrainerBroadcast.appex; sourceTree = BUILT_PRODUCTS_DIR; };'
  % IDS["extProduct"])
A('\t\t%s /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };'
  % ids_file.setdefault("appInfo", uid("file|appInfo")))
A('\t\t%s /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };'
  % ids_file.setdefault("extInfo", uid("file|extInfo")))
A("/* End PBXFileReference section */")

# ---------------- PBXFrameworksBuildPhase ----------------
A("\n/* Begin PBXFrameworksBuildPhase section */")
for key, name in ((IDS["appFrameworks"], APP_T), (IDS["extFrameworks"], EXT_T)):
    A('\t\t%s /* Frameworks */ = {' % key)
    A("\t\t\tisa = PBXFrameworksBuildPhase;")
    A("\t\t\tbuildActionMask = 2147483647;")
    A("\t\t\tfiles = (")
    A("\t\t\t);")
    A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    A("\t\t};")
A("/* End PBXFrameworksBuildPhase section */")

# ---------------- PBXGroup ----------------
A("\n/* Begin PBXGroup section */")
A('\t\t%s = {' % IDS["mainGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
A('\t\t\t\t%s /* Shared */,' % IDS["sharedGroup"])
A('\t\t\t\t%s /* App */,' % IDS["appGroup"])
A('\t\t\t\t%s /* BroadcastExtension */,' % IDS["extGroup"])
A('\t\t\t\t%s /* Resources */,' % IDS["resGroup"])
A('\t\t\t\t%s /* Products */,' % IDS["productsGroup"])
A("\t\t\t);")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")

A('\t\t%s /* Shared */ = {' % IDS["sharedGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
for f in SHARED:
    A("\t\t\t\t%s /* %s */," % (ids_file[f], f))
A("\t\t\t);")
A("\t\t\tpath = Shared;")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")

A('\t\t%s /* App */ = {' % IDS["appGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
for f in APP_ONLY:
    A("\t\t\t\t%s /* %s */," % (ids_file[f], f))
A("\t\t\t\t%s /* Assets.xcassets */," % ids_file["Assets.xcassets"])
A("\t\t\t\t%s /* Info.plist */," % ids_file["appInfo"])
A("\t\t\t);")
A("\t\t\tpath = App;")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")

A('\t\t%s /* BroadcastExtension */ = {' % IDS["extGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
for f in EXT_ONLY:
    A("\t\t\t\t%s /* %s */," % (ids_file[f], f))
A("\t\t\t\t%s /* Info.plist */," % ids_file["extInfo"])
A("\t\t\t);")
A("\t\t\tpath = BroadcastExtension;")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")

A('\t\t%s /* Resources */ = {' % IDS["resGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
A("\t\t\t\t%s /* tpl_rank.bin */," % ids_file["tpl_rank.bin"])
A("\t\t\t);")
A("\t\t\tpath = Resources;")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")

A('\t\t%s /* Products */ = {' % IDS["productsGroup"])
A("\t\t\tisa = PBXGroup;")
A("\t\t\tchildren = (")
A("\t\t\t\t%s /* AOFTrainer.app */," % IDS["appProduct"])
A("\t\t\t\t%s /* AOFTrainerBroadcast.appex */," % IDS["extProduct"])
A("\t\t\t);")
A("\t\t\tname = Products;")
A("\t\t\tsourceTree = \"<group>\";")
A("\t\t};")
A("/* End PBXGroup section */")

# ---------------- PBXNativeTarget ----------------
A("\n/* Begin PBXNativeTarget section */")
A('\t\t%s /* AOFTrainer */ = {' % IDS["appTarget"])
A("\t\t\tisa = PBXNativeTarget;")
A("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"AOFTrainer\" */;" % IDS["appCfgList"])
A("\t\t\tbuildPhases = (")
A("\t\t\t\t%s /* Sources */," % IDS["appSources"])
A("\t\t\t\t%s /* Frameworks */," % IDS["appFrameworks"])
A("\t\t\t\t%s /* Resources */," % IDS["appResources"])
A("\t\t\t\t%s /* Embed Foundation Extensions */," % IDS["appEmbed"])
A("\t\t\t);")
A("\t\t\tbuildRules = (")
A("\t\t\t);")
A("\t\t\tdependencies = (")
A("\t\t\t\t%s /* PBXTargetDependency */," % IDS["dep"])
A("\t\t\t);")
A("\t\t\tname = AOFTrainer;")
A("\t\t\tproductName = AOFTrainer;")
A("\t\t\tproductReference = %s /* AOFTrainer.app */;" % IDS["appProduct"])
A('\t\t\tproductType = "com.apple.product-type.application";')
A("\t\t};")

A('\t\t%s /* AOFTrainerBroadcast */ = {' % IDS["extTarget"])
A("\t\t\tisa = PBXNativeTarget;")
A("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"AOFTrainerBroadcast\" */;" % IDS["extCfgList"])
A("\t\t\tbuildPhases = (")
A("\t\t\t\t%s /* Sources */," % IDS["extSources"])
A("\t\t\t\t%s /* Frameworks */," % IDS["extFrameworks"])
A("\t\t\t\t%s /* Resources */," % IDS["extResources"])
A("\t\t\t);")
A("\t\t\tbuildRules = (")
A("\t\t\t);")
A("\t\t\tdependencies = (")
A("\t\t\t);")
A("\t\t\tname = AOFTrainerBroadcast;")
A("\t\t\tproductName = AOFTrainerBroadcast;")
A("\t\t\tproductReference = %s /* AOFTrainerBroadcast.appex */;" % IDS["extProduct"])
A('\t\t\tproductType = "com.apple.product-type.app-extension";')
A("\t\t};")
A("/* End PBXNativeTarget section */")

# ---------------- PBXProject ----------------
A("\n/* Begin PBXProject section */")
A('\t\t%s /* Project object */ = {' % IDS["project"])
A("\t\t\tisa = PBXProject;")
A("\t\t\tattributes = {")
A("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
A("\t\t\t\tLastSwiftUpdateCheck = 1500;")
A("\t\t\t\tLastUpgradeCheck = 1500;")
A("\t\t\t\tTargetAttributes = {")
A("\t\t\t\t\t%s = {" % IDS["appTarget"])
A("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
A("\t\t\t\t\t};")
A("\t\t\t\t\t%s = {" % IDS["extTarget"])
A("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
A("\t\t\t\t\t};")
A("\t\t\t\t};")
A("\t\t\t};")
A("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"AOFTrainer\" */;" % IDS["projCfgList"])
A('\t\t\tcompatibilityVersion = "Xcode 14.0";')
A("\t\t\tdevelopmentRegion = zh_CN;")
A("\t\t\thasScannedForEncodings = 0;")
A("\t\t\tknownRegions = (")
A("\t\t\t\tzh_CN,")
A("\t\t\t\ten,")
A("\t\t\t\tBase,")
A("\t\t\t);")
A("\t\t\tmainGroup = %s;" % IDS["mainGroup"])
A("\t\t\tproductRefGroup = %s /* Products */;" % IDS["productsGroup"])
A('\t\t\tprojectDirPath = "";')
A('\t\t\tprojectRoot = "";')
A("\t\t\ttargets = (")
A("\t\t\t\t%s /* AOFTrainer */," % IDS["appTarget"])
A("\t\t\t\t%s /* AOFTrainerBroadcast */," % IDS["extTarget"])
A("\t\t\t);")
A("\t\t};")
A("/* End PBXProject section */")

# ---------------- PBXResourcesBuildPhase ----------------
A("\n/* Begin PBXResourcesBuildPhase section */")
A('\t\t%s /* Resources */ = {' % IDS["appResources"])
A("\t\t\tisa = PBXResourcesBuildPhase;")
A("\t\t\tbuildActionMask = 2147483647;")
A("\t\t\tfiles = (")
A("\t\t\t\t%s /* Assets.xcassets in Resources */," % buildfile(APP_T, "Assets.xcassets"))
A("\t\t\t\t%s /* tpl_rank.bin in Resources */," % buildfile(APP_T, "tpl_rank.bin"))
A("\t\t\t);")
A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
A("\t\t};")
A('\t\t%s /* Resources */ = {' % IDS["extResources"])
A("\t\t\tisa = PBXResourcesBuildPhase;")
A("\t\t\tbuildActionMask = 2147483647;")
A("\t\t\tfiles = (")
A("\t\t\t\t%s /* tpl_rank.bin in Resources */," % buildfile(EXT_T, "tpl_rank.bin"))
A("\t\t\t);")
A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
A("\t\t};")
A("/* End PBXResourcesBuildPhase section */")

# ---------------- PBXSourcesBuildPhase ----------------
A("\n/* Begin PBXSourcesBuildPhase section */")
A('\t\t%s /* Sources */ = {' % IDS["appSources"])
A("\t\t\tisa = PBXSourcesBuildPhase;")
A("\t\t\tbuildActionMask = 2147483647;")
A("\t\t\tfiles = (")
for f in SHARED + APP_ONLY:
    A("\t\t\t\t%s /* %s in Sources */," % (buildfile(APP_T, f), f))
A("\t\t\t);")
A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
A("\t\t};")
A('\t\t%s /* Sources */ = {' % IDS["extSources"])
A("\t\t\tisa = PBXSourcesBuildPhase;")
A("\t\t\tbuildActionMask = 2147483647;")
A("\t\t\tfiles = (")
for f in SHARED + EXT_ONLY:
    A("\t\t\t\t%s /* %s in Sources */," % (buildfile(EXT_T, f), f))
A("\t\t\t);")
A("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
A("\t\t};")
A("/* End PBXSourcesBuildPhase section */")

# ---------------- PBXTargetDependency ----------------
A("\n/* Begin PBXTargetDependency section */")
A('\t\t%s /* PBXTargetDependency */ = {' % IDS["dep"])
A("\t\t\tisa = PBXTargetDependency;")
A("\t\t\ttarget = %s /* AOFTrainerBroadcast */;" % IDS["extTarget"])
A("\t\t\ttargetProxy = %s /* PBXContainerItemProxy */;" % IDS["proxy"])
A("\t\t};")
A("/* End PBXTargetDependency section */")

# ---------------- XCBuildConfiguration ----------------
COMMON = """ALWAYS_SEARCH_USER_PATHS = NO;
CLANG_ANALYZER_NONNULL = YES;
CLANG_ENABLE_MODULES = YES;
CLANG_ENABLE_OBJC_ARC = YES;
CLANG_WARN_BOOL_CONVERSION = YES;
CLANG_WARN_CONSTANT_CONVERSION = YES;
CLANG_WARN_EMPTY_BODY = YES;
CLANG_WARN_ENUM_CONVERSION = YES;
CLANG_WARN_INT_CONVERSION = YES;
CLANG_WARN_UNREACHABLE_CODE = YES;
COPY_PHASE_STRIP = NO;
ENABLE_BITCODE = NO;
ENABLE_STRICT_OBJC_MSGSEND = YES;
GCC_C_LANGUAGE_STANDARD = gnu11;
GCC_NO_COMMON_BLOCKS = YES;
IPHONEOS_DEPLOYMENT_TARGET = 15.0;
MTL_FAST_MATH = YES;
SDKROOT = iphoneos;
SWIFT_VERSION = 5.0;"""

A("\n/* Begin XCBuildConfiguration section */")
A('\t\t%s /* Debug */ = {' % IDS["projDebug"])
A("\t\t\tisa = XCBuildConfiguration;")
A("\t\t\tbuildSettings = {")
A(indent(COMMON, 4))
A("\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;")
A("\t\t\t\tENABLE_TESTABILITY = YES;")
A("\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;")
A("\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;")
A('\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (')
A('\t\t\t\t\t"DEBUG=1",')
A('\t\t\t\t\t"$(inherited)",')
A("\t\t\t\t);")
A("\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;")
A("\t\t\t\tONLY_ACTIVE_ARCH = YES;")
A("\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;")
A('\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";')
A("\t\t\t};")
A("\t\t\tname = Debug;")
A("\t\t};")

A('\t\t%s /* Release */ = {' % IDS["projRelease"])
A("\t\t\tisa = XCBuildConfiguration;")
A("\t\t\tbuildSettings = {")
A(indent(COMMON, 4))
A("\t\t\t\tDEBUG_INFORMATION_FORMAT = \"dwarf-with-dsym\";")
A("\t\t\t\tENABLE_NS_ASSERTIONS = NO;")
A("\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;")
A('\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;')
A("\t\t\t\tVALIDATE_PRODUCT = YES;")
A("\t\t\t};")
A("\t\t\tname = Release;")
A("\t\t};")

for tname, key_d, key_r, bundle, plist in (
    (APP_T, "appDebug", "appRelease", APP_BUNDLE, "App/Info.plist"),
    (EXT_T, "extDebug", "extRelease", EXT_BUNDLE, "BroadcastExtension/Info.plist"),
):
    extra = ""
    if tname == APP_T:
        extra = """ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
CODE_SIGN_STYLE = Automatic;
CURRENT_PROJECT_VERSION = 1;
GENERATE_INFOPLIST_FILE = NO;
MARKETING_VERSION = 1.0;
PRODUCT_BUNDLE_IDENTIFIER = %s;
PRODUCT_NAME = "$(TARGET_NAME)";
SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
SUPPORTS_MACCATALYST = NO;
TARGETED_DEVICE_FAMILY = 1;""" % bundle
    else:
        extra = """APPLICATION_EXTENSION_API_ONLY = YES;
CODE_SIGN_STYLE = Automatic;
CURRENT_PROJECT_VERSION = 1;
GENERATE_INFOPLIST_FILE = NO;
LD_RUNPATH_SEARCH_PATHS = (
    "$(inherited)",
    "@executable_path/Frameworks",
    "@executable_path/../../Frameworks",
);
MARKETING_VERSION = 1.0;
PRODUCT_BUNDLE_IDENTIFIER = %s;
PRODUCT_NAME = "$(TARGET_NAME)";
SKIP_INSTALL = YES;
SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
TARGETED_DEVICE_FAMILY = 1;""" % bundle

    for key, cname in ((key_d, "Debug"), (key_r, "Release")):
        A('\t\t%s /* %s */ = {' % (IDS[key], cname))
        A("\t\t\tisa = XCBuildConfiguration;")
        A("\t\t\tbuildSettings = {")
        A(indent(extra, 4))
        A('\t\t\t\tINFOPLIST_FILE = "%s";' % plist)
        A("\t\t\t};")
        A("\t\t\tname = %s;" % cname)
        A("\t\t};")

A("/* End XCBuildConfiguration section */")

# ---------------- XCConfigurationList ----------------
A("\n/* Begin XCConfigurationList section */")
for key, name, d, r in (
    ("projCfgList", "PBXProject \"AOFTrainer\"", "projDebug", "projRelease"),
    ("appCfgList", "PBXNativeTarget \"AOFTrainer\"", "appDebug", "appRelease"),
    ("extCfgList", "PBXNativeTarget \"AOFTrainerBroadcast\"", "extDebug", "extRelease"),
):
    A('\t\t%s /* Build configuration list for %s */ = {' % (IDS[key], name))
    A("\t\t\tisa = XCConfigurationList;")
    A("\t\t\tbuildConfigurations = (")
    A("\t\t\t\t%s /* Debug */," % IDS[d])
    A("\t\t\t\t%s /* Release */," % IDS[r])
    A("\t\t\t);")
    A("\t\t\tdefaultConfigurationIsVisible = 0;")
    A("\t\t\tdefaultConfigurationName = Release;")
    A("\t\t};")
A("/* End XCConfigurationList section */")

A("\t};")
A("\trootObject = %s /* Project object */;" % IDS["project"])
A("}")

proj_dir = os.path.join(ROOT, "AOFTrainer.xcodeproj")
os.makedirs(os.path.join(proj_dir, "xcshareddata", "xcschemes"), exist_ok=True)
os.makedirs(os.path.join(proj_dir, "project.xcworkspace"), exist_ok=True)

with open(os.path.join(proj_dir, "project.pbxproj"), "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")

with open(os.path.join(proj_dir, "project.xcworkspace", "contents.xcworkspacedata"), "w") as f:
    f.write("""<?xml version="1.0" encoding="UTF-8"?>
<Workspace version = "1.0">
   <FileRef location = "self:">
   </FileRef>
</Workspace>
""")

SCHEME = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{APP}"
               BuildableName = "AOFTrainer.app"
               BlueprintName = "AOFTrainer"
               ReferencedContainer = "container:AOFTrainer.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP}"
            BuildableName = "AOFTrainer.app"
            BlueprintName = "AOFTrainer"
            ReferencedContainer = "container:AOFTrainer.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP}"
            BuildableName = "AOFTrainer.app"
            BlueprintName = "AOFTrainer"
            ReferencedContainer = "container:AOFTrainer.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
""".replace("{APP}", IDS["appTarget"])

with open(os.path.join(proj_dir, "xcshareddata", "xcschemes", "AOFTrainer.xcscheme"), "w") as f:
    f.write(SCHEME)

print("generated:", proj_dir)
print("targets:", IDS["appTarget"], IDS["extTarget"])
print("lines:", len(out))
