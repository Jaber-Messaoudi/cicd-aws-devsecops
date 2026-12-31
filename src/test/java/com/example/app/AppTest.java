package com.example.app;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

class AppTest {
    private static HttpServer server;
    private static final HttpClient CLIENT = HttpClient.newHttpClient();

    @BeforeAll
    static void startServer() throws IOException {
        server = App.start(0);
    }

    @AfterAll
    static void stopServer() {
        server.stop(0);
    }

    private HttpResponse<String> call(String method, String path) throws IOException, InterruptedException {
        URI uri = URI.create("http://localhost:" + server.getAddress().getPort() + path);
        HttpRequest request = HttpRequest.newBuilder(uri)
                .method(method, HttpRequest.BodyPublishers.noBody())
                .build();
        return CLIENT.send(request, HttpResponse.BodyHandlers.ofString());
    }

    @Test
    void rootReturnsGreeting() throws Exception {
        HttpResponse<String> response = call("GET", "/");
        assertEquals(200, response.statusCode());
        assertEquals(App.MESSAGE, response.body());
    }

    @Test
    void healthEndpointIsUp() throws Exception {
        assertEquals(200, call("GET", "/healthz").statusCode());
    }

    @Test
    void unknownPathReturns404() throws Exception {
        assertEquals(404, call("GET", "/nope").statusCode());
    }

    @Test
    void postIsRejected() throws Exception {
        assertEquals(405, call("POST", "/").statusCode());
    }

    @Test
    void headHasNoBody() throws Exception {
        HttpResponse<String> response = call("HEAD", "/");
        assertEquals(200, response.statusCode());
        assertEquals("", response.body());
    }
}
