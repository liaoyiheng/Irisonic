package cn.toside.music.liquid.engine

import android.content.Context
import coil.ImageLoader
import coil.disk.DiskCache
import coil.memory.MemoryCache
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.ConnectionPool
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.Dispatcher
import okhttp3.Dns
import okhttp3.HttpUrl
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Response
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException

object HttpClientProvider {
    const val DESKTOP_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    /**
     * Prefer IPv4 addresses ahead of IPv6 while retaining IPv6 as fallback for IPv6-only hosts.
     * OkHttp connects serially per address; on Wi-Fi networks with broken IPv6 routing, trying
     * AAAA records first stalls every request for a full connectTimeout before falling back to IPv4.
     */
    private val ipv4PreferredDns = object : Dns {
        override fun lookup(hostname: String): List<InetAddress> {
            val all = Dns.SYSTEM.lookup(hostname)
            if (all.size <= 1) return all
            val ipv4 = ArrayList<InetAddress>(all.size)
            val other = ArrayList<InetAddress>(all.size)
            for (addr in all) {
                if (addr is Inet4Address) ipv4.add(addr) else other.add(addr)
            }
            if (ipv4.isEmpty() || other.isEmpty()) return all
            ipv4.addAll(other)
            return ipv4
        }
    }

    private val sessionCookieJar = object : CookieJar {
        private val store = ConcurrentHashMap<String, MutableMap<String, Cookie>>()

        override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
            if (cookies.isEmpty()) return
            val now = System.currentTimeMillis()
            for (cookie in cookies) {
                val domainKey = cookie.domain.lowercase()
                val bucket = store.computeIfAbsent(domainKey) { ConcurrentHashMap() }
                val key = "${cookie.name}|${cookie.path}"
                if (cookie.expiresAt < now || cookie.value.isEmpty()) {
                    bucket.remove(key)
                } else {
                    if (bucket.size > 64) {
                        bucket.entries.removeIf { it.value.expiresAt < now }
                    }
                    bucket[key] = cookie
                }
            }
        }

        override fun loadForRequest(url: HttpUrl): List<Cookie> {
            val now = System.currentTimeMillis()
            val matched = ArrayList<Cookie>()
            for ((_, bucket) in store) {
                val it = bucket.entries.iterator()
                while (it.hasNext()) {
                    val cookie = it.next().value
                    if (cookie.expiresAt < now) {
                        it.remove()
                    } else if (cookie.matches(url)) {
                        matched.add(cookie)
                    }
                }
            }
            return matched
        }
    }

    private val platformHeaderInterceptor = Interceptor { chain ->
        val orig = chain.request()
        val host = orig.url.host.lowercase()
        val builder = orig.newBuilder()

        if (orig.header("User-Agent") == null) {
            builder.header("User-Agent", DESKTOP_UA)
        }
        if (orig.header("Referer") == null) {
            when {
                host.contains("126.net") || host.contains("163.com") ->
                    builder.header("Referer", "https://music.163.com/")
                host.contains("gtimg.cn") || host.contains("qq.com") ->
                    builder.header("Referer", "https://y.qq.com/")
                host.contains("kuwo.cn") || host.contains("kwcdn") ->
                    builder.header("Referer", "https://www.kuwo.cn/")
                host.contains("kugou.com") ->
                    builder.header("Referer", "https://www.kugou.com/")
                host.contains("migu.cn") ->
                    builder.header("Referer", "https://music.migu.cn/")
            }
        }
        chain.proceed(builder.build())
    }

    val okHttpClient: OkHttpClient get() = sdkOkHttpClient

    val sdkOkHttpClient: OkHttpClient by lazy {
        isolatedClient(64, 16, idleConnections = 16, keepAliveMinutes = 3)
            .cookieJar(sessionCookieJar)
            .readTimeout(15, TimeUnit.SECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .callTimeout(20, TimeUnit.SECONDS)
            .build()
    }

    val userApiOkHttpClient: OkHttpClient by lazy {
        isolatedClient(32, 8, idleConnections = 12, keepAliveMinutes = 2)
            .cookieJar(CookieJar.NO_COOKIES)
            .connectTimeout(6, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .callTimeout(20, TimeUnit.SECONDS)
            .build()
    }

    val mediaOkHttpClient: OkHttpClient by lazy {
        isolatedClient(64, 16, idleConnections = 16, keepAliveMinutes = 3)
            .addInterceptor(platformHeaderInterceptor)
            .readTimeout(20, TimeUnit.SECONDS)
            .build()
    }

    private fun isolatedClient(
        requestLimit: Int,
        perHostLimit: Int,
        idleConnections: Int,
        keepAliveMinutes: Long,
    ): OkHttpClient.Builder = OkHttpClient.Builder()
        .dns(ipv4PreferredDns)
        .dispatcher(Dispatcher().apply {
            maxRequests = requestLimit
            maxRequestsPerHost = perHostLimit
        })
        .connectionPool(ConnectionPool(idleConnections, keepAliveMinutes, TimeUnit.MINUTES))
        .connectTimeout(5, TimeUnit.SECONDS)

    fun createImageLoader(context: Context): ImageLoader {
        return ImageLoader.Builder(context)
            .okHttpClient(mediaOkHttpClient)
            .memoryCache {
                MemoryCache.Builder(context)
                    .maxSizePercent(0.22)
                    .build()
            }
            .diskCache {
                DiskCache.Builder()
                    .directory(File(context.cacheDir, "image_cache"))
                    .maxSizeBytes(128L * 1024L * 1024L)
                    .build()
            }
            .crossfade(220)
            .respectCacheHeaders(false)
            .build()
    }
}

// enqueue makes bridge calls subject to their own dispatcher's concurrency limits.
internal suspend fun <T> Call.awaitBody(read: (Response) -> T): T = suspendCancellableCoroutine { continuation ->
    continuation.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) {
            continuation.resumeWithException(e)
        }

        override fun onResponse(call: Call, response: Response) {
            continuation.resumeWith(runCatching { response.use(read) })
        }
    })
}
