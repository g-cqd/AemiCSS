// swift-tools-version: 6.4
import CompilerPluginSupport
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let typeCheckBudgetMS = Context.environment["AEMI_TYPECHECK_BUDGET_MS"].flatMap { Int($0) } ?? 100
let timingWarningFlags: [SwiftSetting] = [
    .unsafeFlags([
        "-Xfrontend", "-warn-long-function-bodies=\(typeCheckBudgetMS)",
        "-Xfrontend", "-warn-long-expression-type-checking=\(typeCheckBudgetMS)"
    ])
]

let isDev = Context.environment["AEMICSS_DEV"] != nil
let useLocalDeps = Context.environment["AEMICSS_LOCAL_DEPS"] != nil

let kernelSettings: [SwiftSetting] =
    strictSettings + [.strictMemorySafety()]
    + (isDev ? timingWarningFlags : [])

let testSettings: [SwiftSetting] =
    strictSettings + [.unsafeFlags(["-enable-actor-data-race-checks"])]
    + (isDev ? timingWarningFlags : [])

func familyDependency(_ name: String, from version: Version) -> Package.Dependency {
    if useLocalDeps {
        return .package(name: name, path: "../\(name)")
    }
    return .package(url: "https://github.com/g-cqd/\(name).git", from: version)
}

var packageDependencies: [Package.Dependency] = [
    familyDependency("Aemi", from: "0.1.10"),
    familyDependency("AemiHTML", from: "0.1.4"),
    .package(url: "https://github.com/swiftlang/swift-syntax.git", "603.0.0" ..< "605.0.0")
]

if isDev {
    packageDependencies.append(.package(url: "https://github.com/ordo-one/benchmark", from: "1.38.0"))
}

let lintPlugins: [Target.PluginUsage] =
    isDev ? [.plugin(name: "LintBuild", package: "Aemi")] : []

let package = Package(
    name: "AemiCSS",
    platforms: [.macOS("15.6"), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "AemiCSS", targets: ["AemiCSS"]),
        .library(name: "AemiCSSParser", targets: ["AemiCSSParser"]),
        .library(name: "AemiCSSLinter", targets: ["AemiCSSLinter"]),
        .library(name: "AemiCSSOptimizer", targets: ["AemiCSSOptimizer"])
    ],
    dependencies: packageDependencies,
    targets: [
        .macro(
            name: "AemiCSSMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "AemiMacroSupport", package: "Aemi")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AemiCSS",
            dependencies: [
                "AemiCSSMacros",
                .product(name: "AemiColor", package: "Aemi"),
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiKernels", package: "Aemi")
            ],
            swiftSettings: kernelSettings,
            plugins: lintPlugins
        ),
        .target(
            name: "AemiCSSParser",
            dependencies: [
                "AemiCSS",
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiKernels", package: "Aemi")
            ],
            swiftSettings: kernelSettings,
            plugins: lintPlugins
        ),
        .target(
            name: "AemiCSSLinter",
            dependencies: [
                "AemiCSS",
                "AemiCSSParser",
                .product(name: "AemiColor", package: "Aemi")
            ],
            swiftSettings: kernelSettings,
            plugins: lintPlugins
        ),
        .target(
            name: "AemiCSSOptimizer",
            dependencies: [
                "AemiCSS",
                "AemiCSSParser",
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiHTML", package: "AemiHTML"),
                .product(name: "AemiKernel", package: "Aemi")
            ],
            swiftSettings: kernelSettings,
            plugins: lintPlugins
        ),
        .testTarget(
            name: "AemiCSSTests",
            dependencies: [
                "AemiCSS",
                "AemiCSSParser",
                "AemiCSSLinter",
                "AemiCSSOptimizer",
                .product(name: "AemiColor", package: "Aemi"),
                .product(name: "AemiHTML", package: "AemiHTML"),
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiTestKit", package: "Aemi")
            ],
            swiftSettings: testSettings
        )
    ]
)
