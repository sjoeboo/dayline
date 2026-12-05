import DaylineServerCore
import Hummingbird

let config = ServerConfig.fromEnvironment()
let (application, _) = try await buildApplication(config)
try await application.runService()
