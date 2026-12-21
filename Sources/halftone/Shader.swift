// Shader.metal is embedded in the binary and compiled at runtime with MTLDevice.makeLibrary(source:),
// so building needs no Metal compiler.
let shaderSource = String(decoding: PackageResources.Shader_metal, as: UTF8.self)
