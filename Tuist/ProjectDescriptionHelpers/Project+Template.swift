import ProjectDescription

extension Project {

    static let bundleId = "com.baci.moa"
    static let iosVersion = "17.0"
    static let developmentTeam = "6P4X6KH3P8"

    /// Helper function to create the Project for this ExampleApp
    public static func app(
        module: Module,
        dependencies: [TargetDependency] = [],
        resources: ProjectDescription.ResourceFileElements? = nil,
        coreDataModels: [CoreDataModel] = []
    ) -> Project {
        return makeProject(
            module: module,
            product: .app,
            bundleId: bundleId,// + ".\(module.name)",
            destinations: [.iPhone],
            dependencies: dependencies,
            resources: resources,
            coreDataModels: coreDataModels)
    }

    public static func framework(module: Module,
                                 dependencies: [TargetDependency] = [],
                                 resources: ProjectDescription.ResourceFileElements? = nil,
                                 coreDataModels: [CoreDataModel] = [],
                                 hasTests: Bool = false
    ) -> Project {
        return makeProject(
            module: module,
            product: .framework,
            bundleId: bundleId + ".\(module.name)",
            dependencies: dependencies,
            resources: resources,
            coreDataModels: coreDataModels,
            hasTests: hasTests)
    }

    // MARK: - Private
    private static func makeProject(
        module: Module,
        product: Product,
        bundleId: String,
        schemes: [Scheme] = [],
        destinations: Destinations = .iOS,
        dependencies: [TargetDependency] = [],
        resources: ProjectDescription.ResourceFileElements? = nil,
        coreDataModels: [CoreDataModel] = [],
        hasTests: Bool = false) -> Project {
            var targets = [
                makeTarget(
                    module: module,
                    product: product,
                    bundleId: bundleId,
                    destinations: destinations,
                    sources: ["Sources/**"],
                    resources: resources,
                    dependencies: dependencies,
                    coreDataModels: coreDataModels
                )
            ]
            if hasTests {
                targets.append(.target(
                    name: "\(module.name)Tests",
                    destinations: destinations,
                    product: .unitTests,
                    bundleId: bundleId + "Tests",
                    deploymentTargets: .iOS(self.iosVersion),
                    infoPlist: .default,
                    sources: ["Tests/**"],
                    dependencies: [.target(name: module.name)]
                ))
            }
            return Project(
                name: module.name,
                organizationName: "sanghyeon",
                settings: .settings(
                    base: ["OTHER_SWIFT_FLAGS": "$(inherited) -Xcc -DACCELERATE_NEW_LAPACK"],
                    configurations: [
                        .debug(name: "Debug"),
                        .release(name: "Release")
                    ]),
                targets: targets,
                schemes: schemes)
        }

    private static func makeTarget(
        module: Module,
        product: Product,
        bundleId: String,
        destinations: Destinations = .iOS,
        sources: SourceFilesList?,
        resources: ProjectDescription.ResourceFileElements? = nil,
        dependencies: [TargetDependency] = [],
        coreDataModels: [CoreDataModel] = []) -> Target {

            return .target(
                name: module.name,
                destinations: destinations,
                product: product,
                productName: product == .app ? module.name:nil,
                bundleId: bundleId,
                deploymentTargets: .iOS(self.iosVersion),
                infoPlist: product == .app ? .file(path: "SupportingFiles/Info.plist"):.default,
                sources: sources,
                resources: resources,
                dependencies: dependencies,
                settings: product == .app ? .settings(base: [
                    "CODE_SIGN_STYLE": "Automatic",
                    "DEVELOPMENT_TEAM": SettingValue(stringLiteral: developmentTeam)
                ]) : nil,
                coreDataModels: coreDataModels
            )
        }
}

public extension TargetDependency {
//    static let alamofire: TargetDependency       = .external(name: "Alamofire")
    static let moya: TargetDependency            = .external(name: "Moya")
    static let combineMoya: TargetDependency     = .external(name: "CombineMoya")
    static let snapKit: TargetDependency         = .external(name: "SnapKit")
    static let firebaseCore: TargetDependency = .external(name: "FirebaseCore")
    static let firebaseAnalytics: TargetDependency = .external(name: "FirebaseAnalytics")
    static let firebaseInstallations: TargetDependency = .external(name: "FirebaseInstallations")
//    "FirebaseAuth": .framework,
//    "FirebaseFirestore": .framework,
//    "FirebaseFirestoreInternal": .framework,
//    "FirebaseMessaging": .framework,
//    "GoogleUtilities": .framework,
//    "GTMSessionFetcher": .framework,
//    "nanopb": .framework,
//    "FirebaseSharedSwift": .framework,

//    static let kingfisher: TargetDependency      = .external(name: "Kingfisher")
//    static let lottie: TargetDependency          = .external(name: "Lottie")
}
