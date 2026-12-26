"""Generate a stand-alone XCUITest runner for the already installed preview app."""

import plistlib
import sys
from pathlib import Path
from xml.etree import ElementTree as ET


root = Path(__file__).resolve().parents[2]
name = "PlayerDragUITests"
project = root / "build" / "PlayerDrag" / f"{name}.xcodeproj"
schemes = project / "xcshareddata" / "xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
objects = {}


def add(isa, **fields):
    identifier = f"D12A{len(objects):020X}"
    objects[identifier] = dict(isa=isa, **fields)
    return identifier


def config(**settings):
    debug = add("XCBuildConfiguration", name="Debug", buildSettings=settings)
    return add("XCConfigurationList", buildConfigurations=[debug],
               defaultConfigurationIsVisible="0", defaultConfigurationName="Debug")


source = add("PBXFileReference", lastKnownFileType="sourcecode.swift",
             path=f"../../Tools/Tests/{name}.swift", sourceTree="SOURCE_ROOT")
product = add("PBXFileReference", explicitFileType="wrapper.cfbundle", includeInIndex="0",
              path=f"{name}.xctest", sourceTree="BUILT_PRODUCTS_DIR")
products = add("PBXGroup", name="Products", children=[product], sourceTree="<group>")
group = add("PBXGroup", children=[source, products], sourceTree="<group>")
sources = add("PBXSourcesBuildPhase", files=[add("PBXBuildFile", fileRef=source)],
              buildActionMask="2147483647", runOnlyForDeploymentPostprocessing="0")
frameworks = add("PBXFrameworksBuildPhase", files=[],
                 buildActionMask="2147483647", runOnlyForDeploymentPostprocessing="0")
settings = config(
    GENERATE_INFOPLIST_FILE="YES",
    PRODUCT_BUNDLE_IDENTIFIER=f"local.{name}",
    PRODUCT_NAME="$(TARGET_NAME)",
    TARGETED_DEVICE_FAMILY="1",
    SUPPORTED_PLATFORMS="iphonesimulator",
    SWIFT_VERSION="5.0",
)
target = add("PBXNativeTarget", name=name, productName=name, productReference=product,
             productType="com.apple.product-type.bundle.ui-testing", dependencies=[], buildRules=[],
             buildPhases=[sources, frameworks], buildConfigurationList=settings)
project_id = add("PBXProject", mainGroup=group, productRefGroup=products, targets=[target],
                 buildConfigurationList=config(SDKROOT="iphoneos", IPHONEOS_DEPLOYMENT_TARGET="26.0"),
                 compatibilityVersion="Xcode 14.0", developmentRegion="en", knownRegions=["en", "Base"],
                 projectDirPath="", projectRoot="")
data = dict(archiveVersion="1", classes={}, objectVersion="56", objects=objects, rootObject=project_id)
(project / "project.pbxproj").write_bytes(plistlib.dumps(data, sort_keys=False))

scheme = ET.Element("Scheme", version="1.7")
build = ET.SubElement(scheme, "BuildAction", parallelizeBuildables="NO", buildImplicitDependencies="YES")
entry = ET.SubElement(ET.SubElement(build, "BuildActionEntries"), "BuildActionEntry",
                      buildForTesting="YES", buildForRunning="NO", buildForProfiling="NO",
                      buildForArchiving="NO", buildForAnalyzing="NO")
action = ET.SubElement(scheme, "TestAction", buildConfiguration="Debug", shouldUseLaunchSchemeArgsEnv="NO")
test = ET.SubElement(ET.SubElement(action, "Testables"), "TestableReference", skipped="NO", parallelizable="NO")
for parent in (entry, test):
    ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=target,
                  BuildableName=f"{name}.xctest", BlueprintName=name, ReferencedContainer=f"container:{project.name}")
ET.SubElement(ET.SubElement(action, "EnvironmentVariables"), "EnvironmentVariable",
              key="MELOX_PREVIEW_BUNDLE_ID", value=sys.argv[1], isEnabled="YES")
ET.ElementTree(scheme).write(schemes / f"{name}.xcscheme", encoding="utf-8", xml_declaration=True)
