import io.netty.bootstrap.ServerBootstrap;
import io.netty.buffer.ByteBuf;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFuture;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.EventLoopGroup;
import io.netty.channel.WriteBufferWaterMark;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;

import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;

/**
 * BpDemoServer - Netty 背压演示服务端。
 *
 * <p>用途：配合 {@code BpDemoClient} 观察背压效果。服务端会对每个请求回写较大响应，
 * 在写缓冲区达到高水位后，触发 {@code channel.isWritable()==false}，然后关闭 AUTO_READ，
 * 让“上游读取”暂停，从而实现背压。</p>
 *
 * <p>启动方式（示例）：{@code bash 2-run-server.sh 18080}</p>
 */
public final class BpDemoServer {

    /** 默认监听端口。 */
    private static final int DEFAULT_PORT = 18080;

    /** 单次响应负载大小（字节）。值越大，越容易触发写缓冲区高水位。 */
    private static final int RESPONSE_BYTES = 4 * 1024;

    /** 写缓冲区低水位（字节）。队列从高位降到该值以下，channel 才会重新变成可写。 */
    private static final int LOW_WATER_MARK = 32 * 1024;

    /** 写缓冲区高水位（字节）。队列达到该值后，channel 会变成不可写。 */
    private static final int HIGH_WATER_MARK = 64 * 1024;

    /** 处理多少个请求打印一次进度日志。 */
    private static final int LOG_EVERY_REQUESTS = 500;

    private BpDemoServer() {
        // 工具类风格：不允许实例化。
    }

    /**
     * 程序入口。
     *
     * @param args args[0] 可选，监听端口。例如：18080
     * @throws Exception Netty 启停过程中可能抛出的异常
     */
    public static void main(String[] args) throws Exception {
        int port = parsePort(args, DEFAULT_PORT);
        startServer(port);
    }

    /**
     * 启动服务端并阻塞等待，直到进程被中断或 channel 关闭。
     *
     * @param port 服务端监听端口
     * @throws Exception 启停过程中产生的异常
     */
    private static void startServer(int port) throws Exception {
        // bossGroup：只负责接收新连接（accept）。
        EventLoopGroup bossGroup = new NioEventLoopGroup(1);
        // workerGroup：负责已连接 channel 的读写事件（read/write）。
        EventLoopGroup workerGroup = new NioEventLoopGroup();

        Channel serverChannel = null;
        try {
            ServerBootstrap bootstrap = new ServerBootstrap();
            bootstrap
                    // group(boss, worker):
                    // 第一个参数处理“连接建立事件”；第二个参数处理“连接后的 IO 事件”。
                    .group(bossGroup, workerGroup)
                    // channel(...) 指定服务端使用哪种 Channel 实现。
                    // NioServerSocketChannel 表示基于 Java NIO Selector 的 TCP 服务端实现。
                    .channel(NioServerSocketChannel.class)
                    // childOption(...) 会应用到“每个已接入客户端连接（child channel）”。
                    // WRITE_BUFFER_WATER_MARK 的两个阈值用于判定 channel 是否可写：
                    // 1) 达到高水位 -> isWritable=false；
                    // 2) 下降到低水位以下 -> isWritable=true。
                    .childOption(
                            ChannelOption.WRITE_BUFFER_WATER_MARK,
                            new WriteBufferWaterMark(LOW_WATER_MARK, HIGH_WATER_MARK)
                    )
                    // childHandler(...)：给每个新连接设置 pipeline（处理器链）。
                    .childHandler(new ServerChannelInitializer());

            // bind(port): 绑定端口并开始监听。
            // sync(): 阻塞等待绑定完成，避免后续逻辑在绑定前执行。
            ChannelFuture bindFuture = bootstrap.bind(port).sync();
            serverChannel = bindFuture.channel();
            log("SERVER-MAIN", "server started on port " + port);

            // closeFuture().sync(): 阻塞等待服务端 channel 关闭。
            serverChannel.closeFuture().sync();
        } finally {
            closeQuietly(serverChannel);

            // shutdownGracefully():
            // 让 EventLoop 把队列中的任务处理完，再做资源回收。
            workerGroup.shutdownGracefully().sync();
            bossGroup.shutdownGracefully().sync();
            log("SERVER-MAIN", "event loops shut down");
        }
    }

    /**
     * 解析命令行端口参数。
     *
     * @param args 命令行参数
     * @param defaultPort 默认端口
     * @return 可用端口；若参数缺失或非法，则返回默认端口
     */
    private static int parsePort(String[] args, int defaultPort) {
        if (args == null || args.length == 0) {
            return defaultPort;
        }
        try {
            return Integer.parseInt(args[0]);
        } catch (NumberFormatException e) {
            log("SERVER-MAIN", "invalid port '" + args[0] + "', fallback to " + defaultPort);
            return defaultPort;
        }
    }

    /**
     * 为每个客户端连接安装服务端业务处理器。
     */
    private static final class ServerChannelInitializer extends ChannelInitializer<SocketChannel> {
        @Override
        protected void initChannel(SocketChannel ch) {
            ch.pipeline().addLast(new ServerBackpressureHandler());
        }
    }

    /**
     * 服务端背压处理器。
     *
     * <p>行为：</p>
     * <ol>
     *   <li>收到请求就回写一个固定大小响应；</li>
     *   <li>在 writability 变化时切换 AUTO_READ；</li>
     *   <li>不可写时暂停继续读取，可写后恢复读取。</li>
     * </ol>
     */
    private static final class ServerBackpressureHandler extends ChannelInboundHandlerAdapter {

        /** 已处理请求计数，仅用于日志展示。 */
        private long handledRequests;

        @Override
        public void channelActive(ChannelHandlerContext ctx) {
            log("SERVER", "client connected: " + ctx.channel().remoteAddress());
            ctx.fireChannelActive();
        }

        @Override
        public void channelRead(ChannelHandlerContext ctx, Object msg) {
            handledRequests++;

            // msg 是 Netty 的引用计数对象（ByteBuf）。使用后必须 release，避免内存泄漏。
            ByteBuf in = (ByteBuf) msg;
            in.release();

            // 构造一个较大的响应，快速制造写缓冲区压力。
            ByteBuf out = ctx.alloc().buffer(RESPONSE_BYTES);
            out.writeBytes(ResponsePayloadHolder.BYTES);

            // writeAndFlush(...)：
            // write -> 先写到 Netty outbound buffer；
            // flush -> 触发真正发送到 socket。
            ctx.writeAndFlush(out);

            if (handledRequests % LOG_EVERY_REQUESTS == 0) {
                log("SERVER",
                        "handledRequests=" + handledRequests
                                + ", isWritable=" + ctx.channel().isWritable());
            }
        }

        @Override
        public void channelWritabilityChanged(ChannelHandlerContext ctx) {
            boolean writable = ctx.channel().isWritable();

            // setAutoRead(false):
            // Netty 不再自动从 socket 读取新数据（上游降速），这是背压演示的关键动作。
            // setAutoRead(true):
            // 恢复自动读取，让链路重新流动。
            ctx.channel().config().setAutoRead(writable);

            if (writable) {
                log("SERVER", "writable again -> AUTO_READ ON (resume read)");
                // 手动补一次 read，帮助更快恢复。
                ctx.read();
            } else {
                log("SERVER", "NOT writable -> AUTO_READ OFF (pause read)");
            }

            ctx.fireChannelWritabilityChanged();
        }

        @Override
        public void exceptionCaught(ChannelHandlerContext ctx, Throwable cause) {
            log("SERVER", "exception: " + cause.getMessage());
            ctx.close();
        }
    }

    /**
     * 响应负载缓存。
     *
     * <p>只构造一次，避免每次请求重复构建字符串和字节数组。</p>
     */
    private static final class ResponsePayloadHolder {

        /** 固定响应字节内容。 */
        private static final byte[] BYTES = buildResponseBytes(RESPONSE_BYTES);

        private ResponsePayloadHolder() {
        }

        /**
         * 生成固定长度的演示响应内容。
         *
         * @param bytesLength 响应字节长度
         * @return 指定长度的 UTF-8 字节数组
         */
        private static byte[] buildResponseBytes(int bytesLength) {
            StringBuilder sb = new StringBuilder(bytesLength);
            while (sb.length() < bytesLength) {
                sb.append("BACKPRESSURE_DEMO|");
            }
            String text = sb.substring(0, bytesLength);
            return text.getBytes(StandardCharsets.UTF_8);
        }
    }

    /**
     * 打印带时间和角色前缀的日志，便于课堂演示观察。
     *
     * @param who 日志角色（如 SERVER、SERVER-MAIN）
     * @param text 日志正文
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
