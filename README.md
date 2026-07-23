# TaskQueue

一个基于 Swift 的轻量级任务队列库，支持优先级调度、并发控制和线程安全操作。

## 特性

- ✅ **优先级调度** — 支持 5 级任务优先级，高优先级任务优先执行
- ✅ **并发控制** — 可配置最大并发任务数量
- ✅ **线程安全** — 基于 `DispatchQueue` barrier 和 `NSLock` 实现线程安全
- ✅ **任务生命周期管理** — 支持添加、移除、取消单个或全部任务
- ✅ **Swift 6 兼容** — 支持 Swift 6 严格并发模式

## 要求

- Swift 6.3+
- macOS 10.15+ / iOS 13+ / tvOS 13+ / watchOS 6+

## 安装

### Swift Package Manager

在 `Package.swift` 中添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/your-username/TaskQueue.git", from: "1.0.0")
]
```

或在 Xcode 中通过 **File → Add Package Dependencies** 添加。

## 快速开始

### 1. 创建自定义任务

继承 `BaseTask` 并重写 `main()` 方法，在任务完成时调用 `finish()`：

```swift
import TaskQueue

class DownloadTask: BaseTask {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    override func main() {
        // 执行下载逻辑
        URLSession.shared.dataTask(with: url) { data, _, _ in
            // 处理结果...
            self.finish() // 必须调用，通知队列任务已完成
        }.resume()
    }
}
```

### 2. 创建任务队列并添加任务

```swift
// 创建队列
let queue = TaskQueue(name: "download.queue")

// 添加单个任务
let task = DownloadTask(url: URL(string: "https://example.com/file.zip")!)
queue.addTask(task)

// 添加多个任务（可变参数）
let task1 = DownloadTask(url: url1)
let task2 = DownloadTask(url: url2)
queue.addTask(task1, task2)

// 添加任务数组
let tasks = urls.map { DownloadTask(url: $0) }
queue.addTask(tasks)
```

### 3. 设置优先级

```swift
// 添加时指定优先级（会覆盖任务自身的优先级）
queue.addTask(urgentTask, queuePriority: .veryHigh)
queue.addTask(normalTasks, queuePriority: .normal)

// 或直接设置任务的优先级属性
task.queuePriority = .high
```

### 4. 控制并发数量

```swift
// 默认最大并发数为 10
let queue = TaskQueue()

// 设置最大并发数为 3
queue.maxConcurrentTaskCount = 3

// 串行执行（同一时间只执行一个任务）
queue.maxConcurrentTaskCount = 1
```

### 5. 移除和取消任务

```swift
// 移除单个任务（从待执行队列中移除）
queue.removeTask(task)

// 取消所有任务
queue.cancelAll()
```

## API 参考

### `TaskQueue`

#### 初始化

```swift
public init(name: String = UUID().uuidString, dispatchQoS: DispatchQoS = .default)
```

| 参数 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `name` | `String` | UUID | 队列名称，用于调试标识 |
| `dispatchQoS` | `DispatchQoS` | `.default` | 任务执行时使用的 QoS 等级 |

#### 属性

| 属性 | 类型 | 说明 |
|------|------|------|
| `name` | `String` | 队列名称（只读） |
| `maxConcurrentTaskCount` | `Int` | 最大并发任务数，默认为 `10` |
| `defaultMaxConcurrentTaskCount` | `Int` | 默认最大并发数静态常量，值为 `10` |

#### 方法

```swift
// 添加任务数组，可选覆盖优先级
public func addTask<T: BaseTask>(_ tasks: [T], queuePriority: BaseTask.QueuePriority? = nil)

// 添加可变参数任务，可选覆盖优先级
public func addTask<T: BaseTask>(_ task: T..., queuePriority: BaseTask.QueuePriority? = nil)

// 移除指定任务
public func removeTask<T: BaseTask>(_ task: T)

// 取消所有任务
public func cancelAll()
```

---

### `BaseTask`

所有任务的基类，需要子类化并重写 `main()` 方法。

#### 属性

| 属性 | 类型 | 说明 |
|------|------|------|
| `isCancelled` | `Bool` | 任务是否已被取消（线程安全） |
| `isFinished` | `Bool` | 任务是否已完成（线程安全） |
| `isExecuting` | `Bool` | 任务是否正在执行（线程安全） |
| `queuePriority` | `QueuePriority` | 任务优先级，默认为 `.normal` |

#### 方法

```swift
// 子类必须重写，实现具体任务逻辑
public func main()

// 在 main() 中调用，标记任务完成并通知队列
public func finish()

// 取消任务（仅对待执行状态的任务有效）
public func cancel()
```

> ⚠️ **注意**：`main()` 执行完毕后**必须**调用 `finish()`，否则队列将无法感知任务完成，后续任务不会被调度执行。

---

### `BaseTask.QueuePriority`

任务优先级，数值越大优先级越高。

| 优先级 | rawValue | 说明 |
|--------|----------|------|
| `.veryLow` | `2` | 极低优先级 |
| `.low` | `4` | 低优先级 |
| `.normal` | `8` | 普通优先级（默认） |
| `.high` | `16` | 高优先级 |
| `.veryHigh` | `32` | 极高优先级 |

支持自定义优先级：

```swift
let customPriority = BaseTask.QueuePriority(rawValue: 12) // 介于 normal 和 high 之间
```

## 使用示例

### 图片下载队列

```swift
class ImageDownloadTask: BaseTask {
    let imageURL: URL
    var image: UIImage?

    init(url: URL) {
        self.imageURL = url
    }

    override func main() {
        URLSession.shared.dataTask(with: imageURL) { [weak self] data, _, error in
            guard let self else { return }
            if let data = data {
                self.image = UIImage(data: data)
            }
            self.finish()
        }.resume()
    }
}

// 创建队列，最多同时下载 3 张图片
let imageQueue = TaskQueue(name: "image.download", dispatchQoS: .utility)
imageQueue.maxConcurrentTaskCount = 3

// 添加下载任务，封面图优先级更高
let coverTask = ImageDownloadTask(url: coverURL)
let thumbnailTasks = thumbnailURLs.map { ImageDownloadTask(url: $0) }

imageQueue.addTask(coverTask, queuePriority: .high)
imageQueue.addTask(thumbnailTasks, queuePriority: .normal)
```

### 串行任务队列（依次执行）

```swift
let serialQueue = TaskQueue(name: "serial.queue")
serialQueue.maxConcurrentTaskCount = 1

// 任务将按添加顺序依次执行
for i in 0..<10 {
    let task = MyTask(index: i)
    serialQueue.addTask(task)
}
```

### 支持取消的长时任务

```swift
class LongRunningTask: BaseTask {
    override func main() {
        for i in 0..<1000 {
            // 定期检查是否被取消
            guard !isCancelled else {
                finish()
                return
            }
            // 执行工作...
            processItem(i)
        }
        finish()
    }
}
```

## 已知问题

以下问题已通过测试用例记录，待后续版本修复：

| 问题 | 位置 | 描述 |
|------|------|------|
| `cancel()` 无法取消执行中的任务 | `BaseTask.cancel()` | `guard _isExecuting == false` 导致执行中的任务无法响应取消 |
| `finish()` 在已取消任务上不生效 | `BaseTask.finish()` | `guard _isCancelled == false` 导致取消后调用 `finish()` 无效，可能造成队列阻塞 |
| `removeTask()` 状态不一致 | `TaskQueue.removeTask()` | 先调用 `cancelTask()` 再调用 `finishTask()`，后者被 guard 拦截，`isFinished` 永远为 `false` |
| `cancelAll()` 语义错误 | `TaskQueue.cancelAll()` | 对执行中任务调用 `finishTask()` 而非 `cancelTask()`，导致任务被标记为 finished 而非 cancelled |

## 测试

运行测试套件：

```bash
swift test
```

测试覆盖 29 个用例，包含正常行为验证和已知 Bug 的回归测试：

```
✔ Test run with 29 tests in 2 suites passed after 0.561 seconds.
```

## 许可证

MIT License
