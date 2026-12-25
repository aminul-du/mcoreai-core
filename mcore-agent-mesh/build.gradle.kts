plugins {
    kotlin("jvm") version "2.1.20"
    kotlin("plugin.serialization") version "2.1.20"
    application
}

group = "dev.mcoreai.core"
version = "0.1.0"

repositories {
    mavenCentral()
    maven("https://jetbrains.team")
}

dependencies {
    implementation("ai.koog:koog-agents:0.1.0")
    implementation("io.modelcontextprotocol:kotlin-sdk:0.4.0")
    implementation("io.ktor:ktor-server-netty:3.1.1")
    implementation("com.charleskorn.kaml:kaml:0.72.0")
    implementation("org.postgresql:postgresql:42.7.5")
    implementation("ch.qos.logback:logback-classic:1.5.16")
}

application {
    mainClass.set("dev.mcoreai.core.MainKt")
}
