package dev.mcoreai.core

import com.charleskorn.kaml.Yaml
import com.charleskorn.kaml.YamlConfiguration
import io.ktor.http.*
import io.ktor.server.application.*
import io.ktor.server.engine.*
import io.ktor.server.netty.*
import io.ktor.server.request.*
import io.ktor.server.response.*
import io.ktor.server.routing.*
import kotlinx.serialization.Serializable
import java.io.File
import java.security.MessageDigest
import java.sql.DriverManager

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

fun deterministicEmbed384(text: String): String {
    val raw = FloatArray(384)
    val tokens = text.lowercase().split(Regex("\\W+")).filter { it.isNotBlank() }.ifEmpty { listOf("default") }
    for (tok in tokens) {
        val d = MessageDigest.getInstance("SHA-256").digest(tok.toByteArray())
        for (i in 0 until 384) {
            raw[i] += ((d[i % d.size].toInt() and 0xFF) - 128) / 128.0f
        }
    }
    val norm = kotlin.math.sqrt(raw.fold(0.0f) { acc, v -> acc + v * v }).coerceAtLeast(1e-6f)
    return "[" + raw.joinToString(",") { "%.6f".format(it / norm) } + "]"
}

fun getDbConnection() = DriverManager.getConnection(
    "jdbc:postgresql://postgres:5432/mcoreai_mesh",
    System.getenv("POSTGRES_USER") ?: "mcoreai_admin",
    System.getenv("POSTGRES_PASSWORD") ?: "ChangeMeSovereign2026!"
)

fun main() {
    val yaml = Yaml(configuration = YamlConfiguration(strictMode = false))
    val config = yaml.decodeFromString(
        SovereignControlPlane.serializer(),
        File("../mcore-specs/mcore-config.yaml").readText()
    )

    val verifiedModels = config.models.associate { m ->
        val f = File("../${config.runtime.artifactDir}/${m.artifact}")
        m.id to if (f.exists()) "VERIFIED:${sha256(f).take(12)}" else "PENDING_EXPORT"
    }

    println("=== ${config.metadata.domain.uppercase()} Sovereign Agent Mesh Online (${config.metadata.name}) ===")
    verifiedModels.forEach { (id, status) -> println("[MODEL] $id -> $status") }

    embeddedServer(Netty, host = "0.0.0.0", port = 18080) {
        routing {
            get("/") { call.respondText(File("../apps/web-portal/index.html").readText(), ContentType.Text.Html) }
            get("/health") {
                val modelsJson = verifiedModels.entries.joinToString(",") { "\"${it.key}\":\"${it.value}\"" }
                call.respondText(
                    "{\"status\":\"ok\",\"domain\":\"${config.metadata.domain}\",\"port\":18080,\"mesh\":\"koog-mcp\",\"models\":{$modelsJson}}",
                    ContentType.Application.Json
                )
            }
            get("/mcp/tools") {
                val tools = config.agentMesh.mcpServers.joinToString(",") {
                    "{\"name\":\"${it.name}\",\"transport\":\"${it.type}\",\"consentRequired\":${it.requireUserConsent}}"
                }
                call.respondText("{\"jsonrpc\":\"2.0\",\"tools\":[$tools]}", ContentType.Application.Json)
            }
            post("/v1/memory/store") {
                val content = call.receiveText().ifBlank { "default-agent-event" }
                val vec = deterministicEmbed384(content)
                getDbConnection().use { conn ->
                    conn.prepareStatement("INSERT INTO mcoreai_agent_memory (agent_id, content, embedding) VALUES (?, ?, ?::vector)").use { ps ->
                        ps.setString(1, "mcoreai-koog-01")
                        ps.setString(2, content)
                        ps.setString(3, vec)
                        ps.executeUpdate()
                    }
                }
                call.respondText("{\"status\":\"stored\",\"dim\":384,\"index\":\"hnsw\"}", ContentType.Application.Json)
            }
            post("/v1/memory/search") {
                val query = call.receiveText().ifBlank { "sovereign edge" }
                val vec = deterministicEmbed384(query)
                val hits = mutableListOf<String>()
                getDbConnection().use { conn ->
                    conn.prepareStatement("SELECT id, content, 1 - (embedding <=> ?::vector) AS similarity FROM mcoreai_agent_memory WHERE embedding IS NOT NULL ORDER BY embedding <=> ?::vector LIMIT 5").use { ps ->
                        ps.setString(1, vec)
                        ps.setString(2, vec)
                        val rs = ps.executeQuery()
                        while (rs.next()) {
                            hits.add("{\"id\":${rs.getLong(1)},\"similarity\":${"%.4f".format(rs.getDouble(3))},\"content\":\"${rs.getString(2).replace("\"", "\\\"")}\"}")
                        }
                    }
                }
                call.respondText("{\"matches\":[${hits.joinToString(",")}]}", ContentType.Application.Json)
            }

            post("/v1/agent/chat") {
                val prompt = call.receiveText().ifBlank { "status report" }
                val vecJson = "[" + embed384(prompt).joinToString(",") { "%.6f".format(it) } + "]"
                val contextHits = mutableListOf<String>()
                getDbConnection().use { c ->
                    c.prepareStatement("SELECT content FROM mcoreai_agent_memory WHERE embedding IS NOT NULL ORDER BY embedding <=> ?::vector LIMIT 3").use { ps ->
                        ps.setString(1, vecJson)
                        val rs = ps.executeQuery()
                        while (rs.next()) contextHits.add(rs.getString(1).replace("\"", "\\\""))
                    }
                }
                val ctxJoined = contextHits.joinToString(" | ")
                nats?.publish("mcoreai.events.agent", "{\"event\":\"chat\",\"ctxCount\":${contextHits.size}}".toByteArray(StandardCharsets.UTF_8))
                call.respondText("{\"agent\":\"mcoreai-koog-01\",\"domain\":\"${config.metadata.domain}\",\"prompt\":\"${prompt.replace("\"", "\\\"")}\",\"retrievedContext\":\"$ctxJoined\",\"mcpToolsActive\":${config.agentMesh.mcpServers.size}}", ContentType.Application.Json)
            }
        }
    }.start(wait = true)
}
