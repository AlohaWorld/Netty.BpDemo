import io.netty.bootstrap.Bootstrap;
import io.netty.buffer.ByteBuf;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFuture;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.EventLoopGroup;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioSocketChannel;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.concurrent.TimeUnit;

/**
 * BpDemoClient - Netty 背压演示客户端。
 *
 * <p>用途：向 {@code BpDemoServer} 快速发送大量小请求，并故意“慢速读取响应”，
 * 让服务端更容易出现写缓冲区积压，触发背压。</p>
 *
 * <p>启动方式（示例）：{@code bash 3-run-client.sh 127.0.0.1 18080}</p>
 */
public final class BpDemoClient {

    /** 默认服务端地址。 */
    private static final String DEFAULT_HOST = "127.0.0.1";

    /** 默认服务端端口。 */
    private static final int DEFAULT_PORT = 18080;

    /** 请求数量。值越大，越容易把服务端写缓冲区推到高水位。 */
    private static final int REQUEST_COUNT = 20_000;

    /** 客户端每隔多少毫秒主动 read() 一次。值越大，表示读得越慢。 */
    private static final long CLIENT_READ_INTERVAL_MS = 200L;

    /** 发送请求时，每累计多少条请求 flush 一次。 */
    private static final int FLUSH_EVERY = 200;

    private BpDemoClient() {
        // 工具类风格：不允许实例化。
    }

    /**
     * 程序入口。
     *
     * @param args args[0] 可选，服务端 host；args[1] 可选，服务端端口
     * @throws Exception 连接和关闭过程中可能抛出的异常
     */
    public static void main(String[] args) throws Exception {
        String host = parseHost(args, DEFAULT_HOST);
        int port = parsePort(args, DEFAULT_PORT);
        startClient(host, port);
    }

    /**
     * 启动客户端，连接服务端，并阻塞等待连接关闭。
     *
     * @param host 服务端 IP 或主机名
     * @param port 服务端端口
     * @throws Exception 连接和关闭中的异常
     */
    private static void startClient(String host, int port) throws Exception {
        EventLoopGroup group = new NioEventLoopGroup(1);
        Channel channel = null;
        try {
            Bootstrap bootstrap = new Bootstrap();
            bootstrap
                    // group(...)：指定客户端 IO 线程池。
                    .group(group)
                    // channel(...)：指定客户端 socket 的实现类型。
                    .channel(NioSocketChannel.class)
                    // AUTO_READ=false：
                    // 不自动读取 socket 数据，改成手动/定时调用 read()。
                    // 这样可以在演示里清楚地模拟“慢消费者”。
                    .option(ChannelOption.AUTO_READ, false)
                    // handler(...)：初始化 pipeline。
                    .handler(new ClientChannelInitializer());

            // connect(host, port): 发起 TCP 连接。
            // sync(): 阻塞等待连接完成。
            ChannelFuture connectFuture = bootstrap.connect(host, port).sync();
            channel = connectFuture.channel();
            log("CLIENT-MAIN", "connected to " + host + ":" + port);

            // 阻塞等待连接关闭（例如 Ctrl+C 或服务端断开）。
            channel.closeFuture().sync();
        } finally {
            closeQuietly(channel);
            group.shutdownGracefully().sync();
            log("CLIENT-MAIN", "event loop shut down");
        }
    }

    /**
     * 解析 host 参数。
     *
     * @param args 命令行参数
     * @param defaultHost 默认 host
     * @return host 字符串
     */
    private static String parseHost(String[] args, String defaultHost) {
        if (args == null || args.length == 0) {
            return defaultHost;
        }
        if (args[0] == null || args[0].trim().isEmpty()) {
            return defaultHost;
        }
        return args[0].trim();
    }

    /**
     * 解析端口参数。
     *
     * @param args 命令行参数
     * @param defaultPort 默认端口
     * @return 端口；若参数缺失或非法则返回默认端口
     */
    private static int parsePort(String[] args, int defaultPort) {
        if (args == null || args.length < 2) {
            return defaultPort;
        }
        try {
            return Integer.parseInt(args[1]);
        } catch (NumberFormatException e) {
            log("CLIENT-MAIN", "invalid port '" + args[1] + "', fallback to " + defaultPort);
            return defaultPort;
        }
    }

    /**
     * 初始化客户端 pipeline。
     */
    private static final class ClientChannelInitializer extends ChannelInitializer<SocketChannel> {
        @Override
        protected void initChannel(SocketChannel ch) {
            ch.pipeline().addLast(new ClientSlowReaderHandler());
        }
    }

    /**
     * 客户端业务处理器。
     *
     * <p>行为：</p>
     * <ol>
     *   <li>连接建立后快速发送大量小请求；</li>
     *   <li>定时触发 read()，人为降低读取速度；</li>
     *   <li>统计已接收字节，打印日志便于观察速度变化。</li>
     * </ol>
     */
    private static final class ClientSlowReaderHandler extends ChannelInboundHandlerAdapter {

        /** 发送完成的请求计数，仅用于日志。 */
        private long sentRequests;

        /** 累计接收字节数，仅用于日志。 */
        private long receivedBytes;

        /** 定时 read 任务。 */
        private ScheduledReadTask scheduledReadTask;

        @Override
        public void channelActive(ChannelHandlerContext ctx) {
            log("CLIENT", "channel active: " + ctx.channel().localAddress());

            // 启动慢速读取任务：每隔固定时间只读一次。
            scheduledReadTask = new ScheduledReadTask(ctx, CLIENT_READ_INTERVAL_MS);
            scheduledReadTask.start();

            // 立即快速发送大量请求，形成“请求快、响应慢读”的反差。
            sendBurstRequests(ctx, REQUEST_COUNT);
        }

        /**
         * 快速发送指定数量的请求。
         *
         * @param ctx Netty 上下文
         * @param totalRequests 请求条数
         */
        private void sendBurstRequests(ChannelHandlerContext ctx, int totalRequests) {
            int i;
            for (i = 1; i <= totalRequests; i++) {
                // 构造一个很小的请求（16 字节）。
                ByteBuf req = ctx.alloc().buffer(16);
                req.writeInt(i);                 // 请求序号
                req.writeLong(System.nanoTime()); // 时间戳
                req.writeInt(0xCAFE_BABE);      // 固定标识位
                ctx.write(req);

                // 每 FLUSH_EVERY 条 flush 一次，减少系统调用。
                if (i % FLUSH_EVERY == 0) {
                    ctx.flush();
                }

                if (i % 1000 == 0) {
                    log("CLIENT", "sent requests=" + i);
                }
            }

            // 把最后一批未 flush 的请求发送出去。
            ctx.flush();
            sentRequests = i - 1;
            log("CLIENT", "all requests sent, total=" + sentRequests);
        }

        @Override
        public void channelRead(ChannelHandlerContext ctx, Object msg) {
            // 每次 channelRead 收到的是一个 ByteBuf 分片；
            // TCP 是流协议，不保证“一次读对应一个响应包”。
            ByteBuf buf = (ByteBuf) msg;
            int n = buf.readableBytes();
            receivedBytes += n;
            buf.release();

            if (receivedBytes % (256L * 1024L) < 4096) {
                log("CLIENT", "receivedBytes=" + receivedBytes);
            }
        }

        @Override
        public void channelInactive(ChannelHandlerContext ctx) {
            if (scheduledReadTask != null) {
                scheduledReadTask.stop();
            }
            log("CLIENT", "channel inactive");
            ctx.fireChannelInactive();
        }

        @Override
        public void exceptionCaught(ChannelHandlerContext ctx, Throwable cause) {
            log("CLIENT", "exception: " + cause.getMessage());
            ctx.close();
        }
    }

    /**
     * 周期性 read 任务。
     *
     * <p>当 AUTO_READ=false 时，Netty 不会自动触发读取；该任务用于手动触发读取。</p>
     */
    private static final class ScheduledReadTask implements Runnable {

        private final ChannelHandlerContext ctx;
        private final long intervalMs;
        private volatile boolean running;

        /**
         * @param ctx 客户端 ChannelHandlerContext
         * @param intervalMs 两次 read 之间的间隔（毫秒）
         */
        ScheduledReadTask(ChannelHandlerContext ctx, long intervalMs) {
            this.ctx = ctx;
            this.intervalMs = intervalMs;
        }

        /**
         * 启动定时任务。
         */
        void start() {
            running = true;
            ctx.executor().schedule(this, intervalMs, TimeUnit.MILLISECONDS);
        }

        /**
         * 停止定时任务。
         */
        void stop() {
            running = false;
        }

        @Override
        public void run() {
            if (!running) {
                return;
            }
            if (!ctx.channel().isActive()) {
                return;
            }

            // 每次只读一轮，控制消费节奏。
            ctx.read();

            // 重新调度自己，形成周期任务（不使用 lambda/匿名类）。
            ctx.executor().schedule(this, intervalMs, TimeUnit.MILLISECONDS);
        }
    }

    /**
     * 打印带时间和角色前缀的日志。
     *
     * @param who 日志角色
     * @param text 日志内容
     */
    private static void log(String who, String text) {
        String ts = new SimpleDateFormat("HH:mm:ss.SSS").format(new Date());
        System.out.println(ts + " [" + who + "] " + text);
    }

    /**
     * 安全关闭 channel，并等待关闭完成。
     *
     * @param ch 待关闭 channel，可为 null
     */
    private static void closeQuietly(Channel ch) {
        if (ch == null) {
            return;
        }
        try {
            ch.close().sync();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
