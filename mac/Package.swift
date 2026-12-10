// swift-tools-version: 6.2
// MÊTIS nativa (F0 do docs/MIGRACAO-SWIFT.md): o app em Swift e SwiftUI que nasce ao lado da
// MÊTIS atual e fala com o mesmo núcleo Python. Projeto todo em texto (sem .pbxproj), para o
// lote da coluna Auto integrar por merge sem conflito; o .app é montado por scripts/montar.sh.
import PackageDescription

let package = Package(
    name: "MetisNativo",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "MetisNativo", targets: ["MetisNativo"]),
        .executable(name: "metis-terminal-prova", targets: ["metis-terminal-prova"]),
        .executable(name: "metis-medida-web", targets: ["metis-medida-web"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6"),
    ],
    targets: [
        // Fala com o núcleo: runtime.json, HTTP com token, WebSocket do PTY, tokens do tema.
        // Sem SwiftUI, para os testes e a ferramenta de prova rodarem sem janela.
        .target(name: "MetisNucleo"),
        .executableTarget(
            name: "MetisNativo",
            dependencies: ["MetisNucleo", .product(name: "SwiftTerm", package: "SwiftTerm")]
        ),
        // Prova de fidelidade sem janela: grava o que o PTY manda e passa pelo emulador do SwiftTerm.
        .executableTarget(
            name: "metis-terminal-prova",
            dependencies: ["MetisNucleo", .product(name: "SwiftTerm", package: "SwiftTerm")],
            // Ferramenta de linha de comando que mexe no Terminal de uma fila só: modo Swift 5,
            // para não pagar a checagem estrita de concorrência num código que nunca vai para o app.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Medida da tela React no mesmo motor da MÊTIS atual (WKWebView), numa janela só dela.
        .executableTarget(name: "metis-medida-web", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "MetisNucleoTests", dependencies: ["MetisNucleo"]),
    ]
)
