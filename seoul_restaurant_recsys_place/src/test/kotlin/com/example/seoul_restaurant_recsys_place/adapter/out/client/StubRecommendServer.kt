package com.example.seoul_restaurant_recsys_place.adapter.out.client

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors

data class RecordedRequest(val method: String, val path: String, val headers: Map<String, String>, val body: String)

fun respond(exchange: HttpExchange, status: Int, body: String) {
    val bytes = body.toByteArray()
    exchange.responseHeaders.add("Content-Type", "application/json")
    exchange.sendResponseHeaders(status, bytes.size.toLong())
    exchange.responseBody.write(bytes)
}

/** recommend 를 흉내 내는 로컬 HTTP 스텁. handler 가 상태와 본문을 정한다. */
class StubRecommendServer(
    port: Int = 0,
    private val handler: (RecordedRequest, HttpExchange) -> Unit,
) : AutoCloseable {
    val requests = CopyOnWriteArrayList<RecordedRequest>()
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", port), 0)

    val port: Int get() = server.address.port
    val baseUrl: String get() = "http://127.0.0.1:$port"

    init {
        server.executor = Executors.newCachedThreadPool()
        server.createContext("/") { exchange ->
            val body = exchange.requestBody.readAllBytes().decodeToString()
            val headers = exchange.requestHeaders.entries.associate { it.key.lowercase() to it.value.first() }
            val recorded = RecordedRequest(exchange.requestMethod, exchange.requestURI.path, headers, body)
            requests += recorded
            try {
                handler(recorded, exchange)
            } finally {
                exchange.close()
            }
        }
        server.start()
    }

    override fun close() = server.stop(0)
}
