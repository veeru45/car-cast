#!/usr/bin/env python3
"""Generate CarCast.xcodeproj/project.pbxproj from the source tree.

Deterministic: object IDs are derived from stable keys (md5, 24 hex chars),
so re-running produces the same file. Run from the repo root:
    python3 tools/gen_project.py
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

APP_SOURCES = [
    "CarCast/App/CarCastApp.swift",
    "CarCast/App/ContentView.swift",
    "CarCast/App/SettingsView.swift",
    "CarCast/Player/VideoItem.swift",
    "CarCast/Player/PlaybackManager.swift",
    "CarCast/Player/PlayerView.swift",
    "CarCast/Library/VideoLibrary.swift",
    "CarCast/Library/LibraryView.swift",
    "CarCast/Web/WebBrowserView.swift",
    "CarCast/Playlists/M3UParser.swift",
    "CarCast/Playlists/XtreamClient.swift",
    "CarCast/Playlists/PlaylistStore.swift",
    "CarCast/Playlists/PlaylistsView.swift",
    "CarCast/Cast/CastView.swift",
    "CarCast/Cast/MirrorPreview.swift",
    "CarCast/CarPlay/CarPlaySceneDelegate.swift",
    "CarCast/CarPlay/CarPlayCoordinator.swift",
]
EXT_SOURCES = ["CarCastBroadcast/SampleHandler.swift"]
APP_RESOURCES = ["CarCast/Assets.xcassets"]
APP_FRAMEWORKS = ["CarPlay.framework", "ReplayKit.framework"]

# Files that exist in the tree but are not build sources.
OTHER_FILES = [
    "CarCast/Info.plist",
    "CarCast/CarCast.entitlements",
    "CarCastBroadcast/Info.plist",
    "CarCastBroadcast/CarCastBroadcast.entitlements",
]


def oid(key: str) -> str:
    return hashlib.md5(key.encode()).hexdigest()[:24].upper()


def main() -> int:
    for path in APP_SOURCES + EXT_SOURCES + APP_RESOURCES + OTHER_FILES:
        if not os.path.exists(os.path.join(ROOT, path)):
            print(f"missing: {path}")
            return 1

    build_files = {}
    file_refs = {}
    lines = []

    def add_build_file(key: str, ref_key: str) -> str:
        bid = oid("buildfile:" + key)
        build_files[key] = bid
        lines.append(f"\t\t{bid} /* {os.path.basename(key)} in {key.split(':')[0]} */ = {{isa = PBXBuildFile; fileRef = {oid('fileref:' + ref_key)} /* {os.path.basename(ref_key)} */; }};")
        return bid

    # ---- file references ----
    all_files = APP_SOURCES + EXT_SOURCES + APP_RESOURCES + OTHER_FILES
    for path in all_files:
        fid = oid("fileref:" + path)
        file_refs[path] = fid
        name = os.path.basename(path)
        if path.endswith(".swift"):
            ftype, explicit = "sourcecode.swift", None
        elif path.endswith(".plist"):
            ftype, explicit = "text.plist.xml", None
        elif path.endswith(".entitlements"):
            ftype, explicit = "text.plist.entitlements", None
        elif path.endswith(".xcassets"):
            ftype, explicit = "folder.assetcatalog", None
        else:
            ftype, explicit = "text", None
        extra = f"explicitFileType = {explicit}; " if explicit else f"lastKnownFileType = {ftype}; "
        lines.append(f"\t\t{fid} /* {name} */ = {{isa = PBXFileReference; {extra}path = {path}; sourceTree = \"<group>\"; }};")

    # framework + product refs (system frameworks use SDKROOT paths)
    for fw in APP_FRAMEWORKS:
        fid = oid("fileref:framework:" + fw)
        file_refs["framework:" + fw] = fid
        lines.append(f"\t\t{fid} /* {fw} */ = {{isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = {fw}; path = System/Library/Frameworks/{fw}; sourceTree = SDKROOT; }};")
    app_product = oid("fileref:product:CarCast.app")
    ext_product = oid("fileref:product:CarCastBroadcast.appex")
    lines.append(f"\t\t{app_product} /* CarCast.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = CarCast.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    lines.append(f"\t\t{ext_product} /* CarCastBroadcast.appex */ = {{isa = PBXFileReference; explicitFileType = wrapper.app-extension; includeInIndex = 0; path = CarCastBroadcast.appex; sourceTree = BUILT_PRODUCTS_DIR; }};")

    # ---- build files ----
    app_build_sources = []
    for path in APP_SOURCES:
        bid = oid("buildfile:app:sources:" + path)
        app_build_sources.append(bid)
        lines.append(f"\t\t{bid} /* {os.path.basename(path)} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[path]} /* {os.path.basename(path)} */; }};")
    ext_build_sources = []
    for path in EXT_SOURCES:
        bid = oid("buildfile:ext:sources:" + path)
        ext_build_sources.append(bid)
        lines.append(f"\t\t{bid} /* {os.path.basename(path)} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[path]} /* {os.path.basename(path)} */; }};")
    app_build_resources = []
    for path in APP_RESOURCES:
        bid = oid("buildfile:app:resources:" + path)
        app_build_resources.append(bid)
        lines.append(f"\t\t{bid} /* {os.path.basename(path)} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_refs[path]} /* {os.path.basename(path)} */; }};")
    app_build_frameworks = []
    for fw in APP_FRAMEWORKS:
        bid = oid("buildfile:app:frameworks:" + fw)
        app_build_frameworks.append(bid)
        lines.append(f"\t\t{bid} /* {fw} in Frameworks */ = {{isa = PBXBuildFile; fileRef = {file_refs['framework:' + fw]} /* {fw} */; }};")
    ext_embed = oid("buildfile:app:embed:CarCastBroadcast.appex")
    lines.append(f"\t\t{ext_embed} /* CarCastBroadcast.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {ext_product} /* CarCastBroadcast.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")

    # ---- phases ----
    app_sources_phase = oid("phase:app:sources")
    app_resources_phase = oid("phase:app:resources")
    app_frameworks_phase = oid("phase:app:frameworks")
    app_embed_phase = oid("phase:app:embed")
    ext_sources_phase = oid("phase:ext:sources")
    ext_frameworks_phase = oid("phase:ext:frameworks")
    lines.append(f"\t\t{app_sources_phase} /* Sources */ = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({', '.join(app_build_sources)}); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{app_resources_phase} /* Resources */ = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({', '.join(app_build_resources)}); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{app_frameworks_phase} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({', '.join(app_build_frameworks)}); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{app_embed_phase} /* Embed App Extensions */ = {{isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = \"\"; dstSubfolderSpec = 13; files = ({ext_embed}); name = \"Embed App Extensions\"; runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{ext_sources_phase} /* Sources */ = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({', '.join(ext_build_sources)}); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{ext_frameworks_phase} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};")

    # ---- groups ----
    def group(key: str, children, name: str | None = None, path: str | None = None) -> str:
        gid = oid("group:" + key)
        kids = ", ".join(children)
        name_part = f'name = {name}; ' if name else ""
        path_part = f'path = {path}; ' if path else ""
        lines.append(f"\t\t{gid} /* {name or key} */ = {{isa = PBXGroup; children = ({kids}); {name_part}{path_part}sourceTree = \"<group>\"; }};")
        return gid

    subgroup_ids = {}
    for folder, files in {
        "App": ["CarCast/App/CarCastApp.swift", "CarCast/App/ContentView.swift", "CarCast/App/SettingsView.swift"],
        "Player": ["CarCast/Player/VideoItem.swift", "CarCast/Player/PlaybackManager.swift", "CarCast/Player/PlayerView.swift"],
        "Library": ["CarCast/Library/VideoLibrary.swift", "CarCast/Library/LibraryView.swift"],
        "Web": ["CarCast/Web/WebBrowserView.swift"],
        "Playlists": ["CarCast/Playlists/M3UParser.swift", "CarCast/Playlists/XtreamClient.swift", "CarCast/Playlists/PlaylistStore.swift", "CarCast/Playlists/PlaylistsView.swift"],
        "Cast": ["CarCast/Cast/CastView.swift", "CarCast/Cast/MirrorPreview.swift"],
        "CarPlay": ["CarCast/CarPlay/CarPlaySceneDelegate.swift", "CarCast/CarPlay/CarPlayCoordinator.swift"],
    }.items():
        kids = [file_refs[f] for f in files]
        subgroup_ids[folder] = group("CarCast/" + folder, kids, name=folder, path=folder)
    carcast_children = list(subgroup_ids.values()) + [
        file_refs["CarCast/Info.plist"],
        file_refs["CarCast/CarCast.entitlements"],
        file_refs["CarCast/Assets.xcassets"],
    ]
    carcast_group = group("CarCast", carcast_children, name="CarCast", path="CarCast")
    ext_group = group("CarCastBroadcast", [
        file_refs["CarCastBroadcast/SampleHandler.swift"],
        file_refs["CarCastBroadcast/Info.plist"],
        file_refs["CarCastBroadcast/CarCastBroadcast.entitlements"],
    ], name="CarCastBroadcast", path="CarCastBroadcast")
    products_group = group("Products", [app_product, ext_product], name="Products")
    frameworks_group = group("Frameworks", [file_refs["framework:" + fw] for fw in APP_FRAMEWORKS], name="Frameworks")
    main_group = group("", [carcast_group, ext_group, products_group, frameworks_group], name="CarCast")

    # ---- targets ----
    app_target = oid("target:app")
    ext_target = oid("target:ext")
    dependency = oid("dependency:app->ext")
    lines.append(f"\t\t{dependency} /* PBXTargetDependency */ = {{isa = PBXTargetDependency; target = {ext_target} /* CarCastBroadcast */; targetProxy = {oid('proxy:app->ext')} /* PBXContainerItemProxy */; }};")
    lines.append(f"\t\t{oid('proxy:app->ext')} /* PBXContainerItemProxy */ = {{isa = PBXContainerItemProxy; containerPortal = {oid('project')} /* Project object */; proxyType = 1; remoteGlobalIDString = {ext_target}; remoteInfo = CarCastBroadcast; }};")
    app_config_list = oid("configlist:app")
    ext_config_list = oid("configlist:ext")
    project_config_list = oid("configlist:project")
    lines.append(f"\t\t{app_target} /* CarCast */ = {{isa = PBXNativeTarget; buildConfigurationList = {app_config_list} /* Build configuration list for PBXNativeTarget \"CarCast\" */; buildPhases = ({app_sources_phase} /* Sources */, {app_frameworks_phase} /* Frameworks */, {app_resources_phase} /* Resources */, {app_embed_phase} /* Embed App Extensions */); buildRules = (); dependencies = ({dependency} /* PBXTargetDependency */); name = CarCast; productName = CarCast; productReference = {app_product} /* CarCast.app */; productType = \"com.apple.product-type.application\"; }};")
    lines.append(f"\t\t{ext_target} /* CarCastBroadcast */ = {{isa = PBXNativeTarget; buildConfigurationList = {ext_config_list} /* Build configuration list for PBXNativeTarget \"CarCastBroadcast\" */; buildPhases = ({ext_sources_phase} /* Sources */, {ext_frameworks_phase} /* Frameworks */); buildRules = (); dependencies = (); name = CarCastBroadcast; productName = CarCastBroadcast; productReference = {ext_product} /* CarCastBroadcast.appex */; productType = \"com.apple.product-type.app-extension\"; }};")

    # ---- project ----
    project_id = oid("project")
    lines.append(f"\t\t{project_id} /* Project object */ = {{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 2600; LastUpgradeCheck = 2600; TargetAttributes = {{{app_target} = {{CreatedOnToolsVersion = 26.0; }}; {ext_target} = {{CreatedOnToolsVersion = 26.0; }}; }}; }}; buildConfigurationList = {project_config_list} /* Build configuration list for PBXProject \"CarCast\" */; compatibilityVersion = \"Xcode 14.0\"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base, ); mainGroup = {main_group}; productRefGroup = {products_group} /* Products */; projectDirPath = \"\"; projectRoot = \"\"; targets = ({app_target} /* CarCast */, {ext_target} /* CarCastBroadcast */); }};")

    # ---- build configurations ----
    def config(key: str, name: str, settings: dict) -> str:
        cid = oid("config:" + key)
        body = "; ".join(f"{k} = {v}" for k, v in settings.items())
        lines.append(f"\t\t{cid} /* {name} */ = {{isa = XCBuildConfiguration; buildSettings = {{{body}; }}; name = {name}; }};")
        return cid

    project_debug = config("project:Debug", "Debug", {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
        "CLANG_CXX_LANGUAGE_STANDARD": '"gnu++20"',
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CLANG_ENABLE_OBJC_WEAK": "YES",
        "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING": "YES",
        "CLANG_WARN_BOOL_CONVERSION": "YES",
        "CLANG_WARN_COMMA": "YES",
        "CLANG_WARN_CONSTANT_CONVERSION": "YES",
        "CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS": "YES",
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE": "YES_ERROR",
        "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
        "CLANG_WARN_EMPTY_BODY": "YES",
        "CLANG_WARN_ENUM_CONVERSION": "YES",
        "CLANG_WARN_INFINITE_RECURSION": "YES",
        "CLANG_WARN_INT_CONVERSION": "YES",
        "CLANG_WARN_NON_LITERAL_NULL_CONVERSION": "YES",
        "CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF": "YES",
        "CLANG_WARN_OBJC_LITERAL_CONVERSION": "YES",
        "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
        "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": "YES",
        "CLANG_WARN_RANGE_LOOP_ANALYSIS": "YES",
        "CLANG_WARN_STRICT_PROTOTYPES": "YES",
        "CLANG_WARN_SUSPICIOUS_MOVE": "YES",
        "CLANG_WARN_UNGUARDED_AVAILABILITY": "YES_AGGRESSIVE",
        "CLANG_WARN_UNREACHABLE_CODE": "YES",
        "CLANG_WARN__DUPLICATE_METHOD_MATCH": "YES",
        "COPY_PHASE_STRIP": "NO",
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "ENABLE_TESTABILITY": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_DYNAMIC_NO_PIC": "NO",
        "GCC_NO_COMMON_BLOCKS": "YES",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": '("DEBUG=1", "$(inherited)")',
        "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNDECLARED_SELECTOR": "YES",
        "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
        "GCC_WARN_UNUSED_FUNCTION": "YES",
        "GCC_WARN_UNUSED_VARIABLE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "LOCALIZATION_PREFS": '""',
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "MTL_FAST_MATH": "YES",
        "ONLY_ACTIVE_ARCH": "YES",
        "SDKROOT": "iphoneos",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
    })
    project_release = config("project:Release", "Release", {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
        "CLANG_CXX_LANGUAGE_STANDARD": '"gnu++20"',
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CLANG_ENABLE_OBJC_WEAK": "YES",
        "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING": "YES",
        "CLANG_WARN_BOOL_CONVERSION": "YES",
        "CLANG_WARN_COMMA": "YES",
        "CLANG_WARN_CONSTANT_CONVERSION": "YES",
        "CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS": "YES",
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE": "YES_ERROR",
        "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
        "CLANG_WARN_EMPTY_BODY": "YES",
        "CLANG_WARN_ENUM_CONVERSION": "YES",
        "CLANG_WARN_INFINITE_RECURSION": "YES",
        "CLANG_WARN_INT_CONVERSION": "YES",
        "CLANG_WARN_NON_LITERAL_NULL_CONVERSION": "YES",
        "CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF": "YES",
        "CLANG_WARN_OBJC_LITERAL_CONVERSION": "YES",
        "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
        "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": "YES",
        "CLANG_WARN_RANGE_LOOP_ANALYSIS": "YES",
        "CLANG_WARN_STRICT_PROTOTYPES": "YES",
        "CLANG_WARN_SUSPICIOUS_MOVE": "YES",
        "CLANG_WARN_UNGUARDED_AVAILABILITY": "YES_AGGRESSIVE",
        "CLANG_WARN_UNREACHABLE_CODE": "YES",
        "CLANG_WARN__DUPLICATE_METHOD_MATCH": "YES",
        "COPY_PHASE_STRIP": "NO",
        "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"',
        "ENABLE_NS_ASSERTIONS": "NO",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_NO_COMMON_BLOCKS": "YES",
        "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNDECLARED_SELECTOR": "YES",
        "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
        "GCC_WARN_UNUSED_FUNCTION": "YES",
        "GCC_WARN_UNUSED_VARIABLE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "LOCALIZATION_PREFS": '""',
        "MTL_ENABLE_DEBUG_INFO": "NO",
        "MTL_FAST_MATH": "YES",
        "SDKROOT": "iphoneos",
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "SWIFT_OPTIMIZATION_LEVEL": '"-O"',
        "VALIDATE_PRODUCT": "YES",
    })
    app_debug = config("app:Debug", "Debug", {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CODE_SIGN_ENTITLEMENTS": "CarCast/CarCast.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "CarCast/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "LD_RUNPATH_SEARCH_PATHS": '("$(inherited)", "@executable_path/Frameworks")',
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.veeru.carcast",
        "PRODUCT_NAME": '"$(TARGET_NAME)"',
        "SDKROOT": "iphoneos",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
    })
    app_release = config("app:Release", "Release", {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CODE_SIGN_ENTITLEMENTS": "CarCast/CarCast.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "CarCast/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "LD_RUNPATH_SEARCH_PATHS": '("$(inherited)", "@executable_path/Frameworks")',
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.veeru.carcast",
        "PRODUCT_NAME": '"$(TARGET_NAME)"',
        "SDKROOT": "iphoneos",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
    })
    ext_debug = config("ext:Debug", "Debug", {
        "APPLICATION_EXTENSION_API_ONLY": "YES",
        "CODE_SIGN_ENTITLEMENTS": "CarCastBroadcast/CarCastBroadcast.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "CarCastBroadcast/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.veeru.carcast.CarCastBroadcast",
        "PRODUCT_NAME": '"$(TARGET_NAME)"',
        "SDKROOT": "iphoneos",
        "SKIP_INSTALL": "YES",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
    })
    ext_release = config("ext:Release", "Release", {
        "APPLICATION_EXTENSION_API_ONLY": "YES",
        "CODE_SIGN_ENTITLEMENTS": "CarCastBroadcast/CarCastBroadcast.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "CarCastBroadcast/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "26.4",
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.veeru.carcast.CarCastBroadcast",
        "PRODUCT_NAME": '"$(TARGET_NAME)"',
        "SDKROOT": "iphoneos",
        "SKIP_INSTALL": "YES",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
    })
    lines.append(f"\t\t{project_config_list} /* Build configuration list for PBXProject \"CarCast\" */ = {{isa = XCConfigurationList; buildConfigurations = ({project_debug} /* Debug */, {project_release} /* Release */); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};")
    lines.append(f"\t\t{app_config_list} /* Build configuration list for PBXNativeTarget \"CarCast\" */ = {{isa = XCConfigurationList; buildConfigurations = ({app_debug} /* Debug */, {app_release} /* Release */); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};")
    lines.append(f"\t\t{ext_config_list} /* Build configuration list for PBXNativeTarget \"CarCastBroadcast\" */ = {{isa = XCConfigurationList; buildConfigurations = ({ext_debug} /* Debug */, {ext_release} /* Release */); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};")

    header = """// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {
"""
    footer = f"""	}};
	rootObject = {project_id} /* Project object */;
}}
"""
    out_dir = os.path.join(ROOT, "CarCast.xcodeproj")
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "project.pbxproj"), "w") as fh:
        fh.write(header)
        fh.write("\n".join(lines))
        fh.write("\n")
        fh.write(footer)
    print("wrote CarCast.xcodeproj/project.pbxproj")
    return 0


if __name__ == "__main__":
    sys.exit(main())
