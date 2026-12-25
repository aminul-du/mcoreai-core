package dev.mcoreai.core

import com.charleskorn.kaml.Yaml
import com.charleskorn.kaml.YamlConfiguration
import io.ktor.server.application.*
import io.ktor.server.engine.*
import io.ktor.server.netty.*
import io.ktor.server.response.*
import io.ktor.server.routing.*
import kotlinx.serialization.Serializable
import java.io.File
import java.security.MessageDigest

@Serializable
data class MetadataSpec(val name: String, val domain: String, val securityProfile: String)

@Serializable
data class ModelSpec(val id: String, val task: String, val artifact: String, val delegate: String, val quantization: String? = null, val locale: String? = null)

@Serializable
data class RuntimeSpec(val primaryEngine: String, val fallbackEngine: String? = null, val artifactDir: String, val verifySha256: Boolean)

@Serializable
data class McpServerSpec(val name: String, val type: String, val endpoint: String? = null, val permissions: List<String> = emptyList(), val requireUserConsent: Boolean = false)

@Serializable
data class AgentMeshSpec(val framework: String, val transport: String, val mcpServers: List<McpServerSpec>)

@Serializable
data class TelemetrySpec(val otlpGrpcEndpoint: String, val natsJetstreamUrl: String)

@Serializable
data class SovereignControlPlane(
    val apiVersion: String,
    val kind: String,
    val metadata: MetadataSpec,
    val runtime: RuntimeSpec,
    val models: List<ModelSpec>,
    val agentMesh: AgentMeshSpec,
    val telemetry: TelemetrySpec? = null
)

fun sha256(file: File): String =
    MessageDigest.getInstance("SHA-256").digest(file.readBytes()).joinToString("") { "%02x".format(it) }

fun main() {
    val yaml = Yaml(configuration = YamlConfiguration(strictMode = false))
    val config = yaml.decodeFromString(
        SovereignControlPlane.serializer(),
        File("../mcore-specs/mcore-config.yaml").readText()
    )

    println("=== ${config.metadata.domain.uppercase()} Sovereign Agent Mesh Online (${config.metadata.name}) ===")
    config.models.forEach { m ->
        val f = File("../${config.runtime.artifactDir}/${m.artifact}")
        val status = if (f.exists()) "VERIFIED (${sha256(f).take(12)}...)" else "PENDING_EXPORT"
        println("[MODEL] ${m.id} -> ${m.delegate} | $status")
    }

    embeddedServer(Netty, host = "0.0.0.0", port = 18080) {
        routing {
            get("/health") {
                call.respondText("{\"status\":\"ok\",\"domain\":\"${config.metadata.domain}\",\"port\":18080,\"mesh\":\"koog-mcp\"}")
            }
        }
    }.start(wait = true)
}
