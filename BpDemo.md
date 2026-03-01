# BpDemo 使用说明（Netty 背压演示）

本文说明如何准备环境、编译并运行以下两个文件：

- `BpDemoServer.java`
- `BpDemoClient.java`

目标是让你观察到：当客户端读取很慢时，服务端写缓冲区达到高水位，触发背压（暂停读取）；当缓冲区回落后再恢复读取。

---

## 1. 准备编译环境

### 1.1 安装 JDK

建议使用 JDK 8 或更高版本（推荐 JDK 17）。

推荐下载 Azul Zulu（JDK/JRE）：

- JDK: https://www.azul.com/downloads/?package=jdk
- JRE: https://www.azul.com/downloads/?package=jre

检查是否已安装：

```bash
javac -version
java -version
```

### 1.2 准备 Netty 依赖

本示例使用 Netty 4.1.100.Final 的核心模块 jar（`netty-common` / `netty-buffer` / `netty-transport` / `netty-resolver`）。

推荐使用一键脚本（会下载到 `lib/` 并校验文件大小）：

```bash
bash 0-setup-deps.sh
```

Windows：

```bat
0-setup-deps.bat
```

脚本会优先使用 `curl`，否则使用 `wget`。如果两者都没有，会提示安装地址。  
手动方式如下（等价）：

```bash
mkdir -p lib
curl -L -o lib/netty-common-4.1.100.Final.jar \
  https://repo1.maven.org/maven2/io/netty/netty-common/4.1.100.Final/netty-common-4.1.100.Final.jar
curl -L -o lib/netty-buffer-4.1.100.Final.jar \
  https://repo1.maven.org/maven2/io/netty/netty-buffer/4.1.100.Final/netty-buffer-4.1.100.Final.jar
curl -L -o lib/netty-transport-4.1.100.Final.jar \
  https://repo1.maven.org/maven2/io/netty/netty-transport/4.1.100.Final/netty-transport-4.1.100.Final.jar
curl -L -o lib/netty-resolver-4.1.100.Final.jar \
  https://repo1.maven.org/maven2/io/netty/netty-resolver/4.1.100.Final/netty-resolver-4.1.100.Final.jar
```

如果你希望使用其他 4.1.x 版本，只需把命令中的版本号统一替换即可。  
类路径建议统一写成 `lib/*`，避免单独维护 jar 名称。

---

## 2. 编译并打包 Jar

在本目录执行：

```bash
bash 1-compile.sh
```

> `1-compile.sh` / `1-compile.bat` 会检查 `java/javac/jar` 和 Java 版本（>=8），缺失时会提示 Azul 下载地址。

成功后会生成：

- `bin/BpDemoServer.jar`
- `bin/BpDemoClient.jar`

---

## 3. 运行

需要两个终端窗口：

### 3.1 终端 A：先启动服务端

```bash
bash 2-run-server.sh 18080
```

> 运行脚本会检查 `java` 与 Java 版本（>=8）。

参数说明：

- `18080`：服务端监听端口（可省略，省略时默认 18080）

### 3.2 终端 B：启动客户端

```bash
bash 3-run-client.sh 127.0.0.1 18080
```

> 运行脚本会检查 `java` 与 Java 版本（>=8）。

参数说明：

- `127.0.0.1`：服务端地址（可省略，默认 127.0.0.1）
- `18080`：服务端端口（可省略，默认 18080）

Windows 下可直接使用批处理脚本：

```bat
0-setup-deps.bat
1-compile.bat
2-run-server.bat 18080
3-run-client.bat 127.0.0.1 18080
```

---

## 4. 会发生什么现象

### 4.1 客户端现象

- 客户端会很快打出 `sent requests=...`，表示请求发送很快。
- 客户端读取响应是“定时 read()”，所以 `receivedBytes=...` 增长相对慢。

### 4.2 服务端现象（背压核心）

服务端日志会周期性出现类似输出：

- `NOT writable -> AUTO_READ OFF (pause read)`
- `writable again -> AUTO_READ ON (resume read)`

含义：

1. 服务端写缓冲区达到**高水位**，`isWritable=false`。
2. 服务端关闭 `AUTO_READ`，暂停继续读入新请求（上游降速）。
3. 发送出去一部分数据后，缓冲区降到**低水位**以下，`isWritable=true`。
4. 服务端重新打开 `AUTO_READ`，恢复读取。

这就是背压：下游慢时，上游主动减速，避免内存无限堆积。

---

## 5. 如何更明显地观察背压

你可以改源码中的参数后重新编译运行：

### 5.1 在 `BpDemoClient.java` 中

- `CLIENT_READ_INTERVAL_MS`：增大（例如 200 -> 500），客户端读得更慢，背压更明显。
- `REQUEST_COUNT`：增大（例如 20000 -> 50000），更容易持续触发背压。

### 5.2 在 `BpDemoServer.java` 中

- `RESPONSE_BYTES`：增大（例如 4KB -> 8KB），服务端每次回写更多数据，更快触发高水位。
- `HIGH_WATER_MARK`：减小，触发 `NOT writable` 会更频繁。

---

## 6. 课堂讲解建议（可选）

可以按下面顺序讲：

1. 先说明 `AUTO_READ=true` 与 `AUTO_READ=false` 的差别。
2. 再说明 `WRITE_BUFFER_WATER_MARK(low, high)` 的高低水位语义。
3. 最后让学生观察 `channelWritabilityChanged` 日志，理解背压是如何“自动调速”的。
