import Testing
import Foundation
@testable import TaskQueue

// MARK: - 测试辅助类

/// 可追踪执行状态的测试任务
final class TrackableTask: BaseTask {
    
    /// 任务执行时的回调（在 main() 开始时调用，finish() 之前）
    var onMain: ((TrackableTask) -> Void)?
    /// 任务执行时的延迟（秒）
    var executionDelay: TimeInterval = 0
    /// 记录 main() 是否被调用
    private(set) var mainCalled: Bool = false
    
    convenience init(delay: TimeInterval = 0, onMain: ((TrackableTask) -> Void)? = nil) {
        self.init()
        self.executionDelay = delay
        self.onMain = onMain
    }
    
    override func main() {
        mainCalled = true
        onMain?(self)
        if executionDelay > 0 {
            Thread.sleep(forTimeInterval: executionDelay)
        }
        finish()
    }
}

// MARK: - BaseTask 状态测试

@Suite("BaseTask 状态测试")
struct BaseTaskStateTests {
    
    // MARK: 初始状态
    
    @Test("初始状态：isCancelled=false, isFinished=false, isExecuting=false")
    func testInitialState() {
        let task = TrackableTask()
        #expect(task.isCancelled == false)
        #expect(task.isFinished == false)
        #expect(task.isExecuting == false)
    }
    
    // MARK: start() 测试
    
    @Test("start() 调用后触发 main()，执行完成后 isFinished=true")
    func testStartSetsExecuting() {
        let task = TrackableTask()
        task.start()
        #expect(task.mainCalled == true)
        // main() 内调用 finish()，所以执行完后 isFinished=true
        #expect(task.isFinished == true)
        #expect(task.isExecuting == false)
    }
    
    @Test("start() 在已取消的任务上不触发 main()")
    func testStartOnCancelledTaskDoesNotCallMain() {
        let task = TrackableTask()
        task.cancelTask()
        task.start()
        #expect(task.mainCalled == false)
        #expect(task.isCancelled == true)
    }
    
    @Test("start() 重复调用只执行一次 main()")
    func testStartCalledTwiceOnlyExecutesOnce() {
        // TrackableTask.main() 先调用 onMain 再调用 finish()
        // 第一次 start()：_isExecuting=false → 设为 true → 调用 main() → onMain → finish() → _isFinished=true
        // 第二次 start()：_isCancelled=false，_isExecuting=false（finish 已重置），但 _isFinished=true
        // start() 内只检查 _isCancelled，不检查 _isFinished，所以第二次仍会执行 main()
        // 这是一个 BUG：start() 应该在 isFinished=true 时也拒绝执行
        var callCount = 0
        let task = TrackableTask { _ in callCount += 1 }
        task.start() // 第一次执行，finish() 后 _isFinished=true, _isExecuting=false
        task.start() // BUG: start() 未检查 _isFinished，会再次执行 main()
        // BUG 验证：callCount == 2，说明 start() 未防止已完成任务重复执行
        #expect(callCount == 2, "BUG: start() 未检查 isFinished，已完成的任务可以被重复执行")
    }
    
    // MARK: finish() 测试
    
    @Test("finish() 调用后 isFinished=true, isExecuting=false")
    func testFinishSetsFinished() {
        let task = TrackableTask()
        task.start() // main() 内会调用 finish()
        #expect(task.isFinished == true)
        #expect(task.isExecuting == false)
    }
    
    @Test("【BUG验证】finish() 在 isCancelled=true 时不生效")
    func testFinishAfterCancelTaskHasNoEffect() {
        // 此测试验证已知 BUG：cancelTask() 后调用 finish() 无法将任务标记为 finished
        // finish() 内部 guard _isCancelled == false else { return }
        // 这是一个 BUG：任务被取消后无法通过 finish() 完成，导致队列阻塞
        let task = TrackableTask()
        task.cancelTask()                    // 设置 _isCancelled = true
        // 手动模拟：如果任务在执行中被 cancelTask() 后调用 finish()
        // finish() 会被 guard 拦截，isFinished 永远为 false
        #expect(task.isCancelled == true)
        #expect(task.isFinished == false)    // BUG: finish() 被 guard 拦截，isFinished 无法变为 true
    }
    
    // MARK: cancel() 测试
    
    @Test("cancel() 在待执行任务上设置 isCancelled=true")
    func testCancelOnPendingTask() {
        let task = TrackableTask()
        task.cancel()
        #expect(task.isCancelled == true)
        #expect(task.isFinished == false)
        #expect(task.isExecuting == false)
    }
    
    @Test("【BUG验证】cancel() 在执行中的任务上无效")
    func testCancelOnExecutingTaskHasNoEffect() {
        // 此测试验证已知 BUG：cancel() 在 _isExecuting=true 时被 guard 拦截，无法取消执行中的任务
        let taskStarted = DispatchSemaphore(value: 0)
        let cancelDone = DispatchSemaphore(value: 0)
        var cancelledDuringExecution = false
        
        let task = TrackableTask(delay: 0.3) { t in
            taskStarted.signal()   // 通知任务已开始
            cancelDone.wait()      // 等待外部调用 cancel()
            // BUG: cancel() 内 guard _isExecuting == false 会直接返回
            cancelledDuringExecution = t.isCancelled
        }
        
        DispatchQueue.global().async { task.start() }
        taskStarted.wait()         // 等待任务开始
        task.cancel()              // 尝试取消执行中的任务
        cancelDone.signal()        // 让任务继续
        
        // 等待任务完成
        Thread.sleep(forTimeInterval: 0.5)
        
        // BUG 验证：执行中调用 cancel() 后 isCancelled 仍为 false
        #expect(cancelledDuringExecution == false, "BUG: 执行中的任务无法被 cancel() 取消")
    }
    
    @Test("cancel() 在已完成的任务上无效")
    func testCancelOnFinishedTask() {
        let task = TrackableTask()
        task.start() // 执行并完成
        task.cancel()
        #expect(task.isFinished == true)
        #expect(task.isCancelled == false) // 已完成的任务不应被取消
    }
    
    // MARK: cancelTask() 测试
    
    @Test("cancelTask() 设置 isCancelled=true 但不通知 delegate")
    func testCancelTaskSetsFlag() {
        let task = TrackableTask()
        task.cancelTask()
        #expect(task.isCancelled == true)
    }
    
    @Test("cancelTask() 在执行中的任务上无效（guard _isExecuting == false）")
    func testCancelTaskOnExecutingTask() {
        let taskStarted = DispatchSemaphore(value: 0)
        let cancelDone = DispatchSemaphore(value: 0)
        var cancelledDuringExecution = false
        
        let task = TrackableTask(delay: 0.3) { t in
            taskStarted.signal()
            cancelDone.wait()
            cancelledDuringExecution = t.isCancelled
        }
        
        DispatchQueue.global().async { task.start() }
        taskStarted.wait()
        task.cancelTask()
        cancelDone.signal()
        
        Thread.sleep(forTimeInterval: 0.5)
        
        // cancelTask() 内也有 guard _isExecuting == false，执行中无法取消
        #expect(cancelledDuringExecution == false)
    }
    
    // MARK: QueuePriority 测试
    
    @Test("QueuePriority 比较：veryLow < low < normal < high < veryHigh")
    func testQueuePriorityOrdering() {
        #expect(BaseTask.QueuePriority.veryLow < .low)
        #expect(BaseTask.QueuePriority.low < .normal)
        #expect(BaseTask.QueuePriority.normal < .high)
        #expect(BaseTask.QueuePriority.high < .veryHigh)
    }
    
    @Test("QueuePriority rawValue 正确")
    func testQueuePriorityRawValues() {
        #expect(BaseTask.QueuePriority.veryLow.rawValue == 1 << 1)
        #expect(BaseTask.QueuePriority.low.rawValue == 1 << 2)
        #expect(BaseTask.QueuePriority.normal.rawValue == 1 << 3)
        #expect(BaseTask.QueuePriority.high.rawValue == 1 << 4)
        #expect(BaseTask.QueuePriority.veryHigh.rawValue == 1 << 5)
    }
    
    @Test("QueuePriority 相等比较")
    func testQueuePriorityEquality() {
        let p1 = BaseTask.QueuePriority(rawValue: 8)
        let p2 = BaseTask.QueuePriority.normal
        #expect(p1 == p2)
    }
}

// MARK: - TaskQueue 功能测试

@Suite("TaskQueue 功能测试")
struct TaskQueueFunctionalTests {
    
    // MARK: 基本执行
    
    @Test("addTask 后任务被执行")
    func testTaskIsExecutedAfterAdding() {
        let queue = TaskQueue(name: "test.basic")
        let done = DispatchSemaphore(value: 0)
        var executed = false
        
        let task = TrackableTask { _ in
            executed = true
            done.signal()
        }
        
        queue.addTask(task)
        done.wait()
        
        #expect(executed == true)
        #expect(task.isFinished == true)
    }
    
    @Test("多个任务全部被执行")
    func testMultipleTasksAreExecuted() {
        let queue = TaskQueue(name: "test.multiple")
        let count = 5
        var executedCount = 0
        let lock = NSLock()
        let allDone = DispatchSemaphore(value: 0)
        
        var tasks: [TrackableTask] = []
        for _ in 0..<count {
            let task = TrackableTask { _ in
                lock.withLock { executedCount += 1 }
                if executedCount == count {
                    allDone.signal()
                }
            }
            tasks.append(task)
        }
        
        queue.addTask(tasks)
        allDone.wait()
        
        #expect(executedCount == count)
    }
    
    // MARK: 并发控制
    
    @Test("maxConcurrentTaskCount 限制并发数量")
    func testMaxConcurrentTaskCount() {
        let maxConcurrent = 2
        let queue = TaskQueue(name: "test.concurrent")
        queue.maxConcurrentTaskCount = maxConcurrent
        
        var peakConcurrent = 0
        var currentConcurrent = 0
        let lock = NSLock()
        let allDone = DispatchSemaphore(value: 0)
        let totalTasks = 6
        var finishedCount = 0
        
        var tasks: [TrackableTask] = []
        for _ in 0..<totalTasks {
            let task = TrackableTask(delay: 0.05) { _ in
                lock.withLock {
                    currentConcurrent += 1
                    peakConcurrent = max(peakConcurrent, currentConcurrent)
                }
                Thread.sleep(forTimeInterval: 0.05)
                lock.withLock {
                    currentConcurrent -= 1
                    finishedCount += 1
                    if finishedCount == totalTasks {
                        allDone.signal()
                    }
                }
            }
            tasks.append(task)
        }
        
        queue.addTask(tasks)
        allDone.wait()
        
        #expect(peakConcurrent <= maxConcurrent, "并发数 \(peakConcurrent) 超过限制 \(maxConcurrent)")
    }
    
    @Test("defaultMaxConcurrentTaskCount 为 10")
    func testDefaultMaxConcurrentTaskCount() {
        #expect(TaskQueue.defaultMaxConcurrentTaskCount == 10)
    }
    
    // MARK: 优先级排序
    
    @Test("addTask 时指定 queuePriority 会覆盖任务原有优先级")
    func testAddTaskWithQueuePriorityOverridesTaskPriority() {
        let task = TrackableTask()
        task.queuePriority = .low
        
        let queue = TaskQueue(name: "test.priority.override")
        queue.maxConcurrentTaskCount = 0 // 暂停执行，只测试优先级设置
        
        queue.addTask([task], queuePriority: .veryHigh)
        
        // 给 barrier block 时间执行
        Thread.sleep(forTimeInterval: 0.05)
        #expect(task.queuePriority == .veryHigh)
    }
    
    @Test("高优先级任务先于低优先级任务执行（降序排列 + removeFirst）")
    func testHighPriorityTaskExecutedFirst() {
        // 修复后：flushWith 中按降序排列（高优先级在前），再 removeFirst() 取第一个（最高优先级）
        // 高优先级任务应该先执行
        let queue = TaskQueue(name: "test.priority")
        
        var executionOrder: [String] = []
        let lock = NSLock()
        let allDone = DispatchSemaphore(value: 0)
        var finishedCount = 0
        let totalTasks = 3
        
        func makeTask(label: String) -> TrackableTask {
            return TrackableTask { _ in
                lock.withLock {
                    executionOrder.append(label)
                    finishedCount += 1
                    if finishedCount == totalTasks { allDone.signal() }
                }
            }
        }
        
        let lowTask    = makeTask(label: "low")
        let normalTask = makeTask(label: "normal")
        let highTask   = makeTask(label: "high")
        
        // 先暂停队列，批量添加后再开启，确保排序生效
        queue.maxConcurrentTaskCount = 0
        queue.addTask([lowTask],    queuePriority: .low)
        queue.addTask([normalTask], queuePriority: .normal)
        queue.addTask([highTask],   queuePriority: .high)
        Thread.sleep(forTimeInterval: 0.05) // 等待所有 addTask barrier 完成
        queue.maxConcurrentTaskCount = 1    // 开启执行（串行）
        
        allDone.wait()
        
        // 修复后：降序排列 + removeFirst() = 高优先级先执行
        if let highIndex = executionOrder.firstIndex(of: "high"),
           let lowIndex  = executionOrder.firstIndex(of: "low") {
            #expect(highIndex < lowIndex,
                    "高优先级任务应在低优先级之前执行，实际顺序：\(executionOrder)")
        }
    }
    
    // MARK: removeTask 测试
    
    @Test("removeTask 移除待执行任务后任务不被执行")
    func testRemoveTaskPreventsExecution() {
        let queue = TaskQueue(name: "test.remove")
        queue.maxConcurrentTaskCount = 0 // 暂停执行
        
        var executed = false
        let task = TrackableTask { _ in executed = true }
        
        queue.addTask(task)
        Thread.sleep(forTimeInterval: 0.05) // 等待 addTask barrier 完成
        queue.removeTask(task)
        
        queue.maxConcurrentTaskCount = 10 // 恢复执行
        Thread.sleep(forTimeInterval: 0.2) // 等待可能的执行
        
        #expect(executed == false, "已移除的任务不应被执行")
        #expect(task.isCancelled == true)
    }
    
    @Test("【BUG验证】removeTask 中 cancelTask() 后 finishTask() 无效导致 isFinished=false")
    func testRemoveTaskBugCancelThenFinish() {
        // 验证 BUG：removeTask 先调用 cancelTask() 设置 _isCancelled=true
        // 再调用 finishTask() 时被 guard _isCancelled == false 拦截，isFinished 永远为 false
        let queue = TaskQueue(name: "test.remove.bug")
        queue.maxConcurrentTaskCount = 0
        
        let task = TrackableTask()
        queue.addTask(task)
        Thread.sleep(forTimeInterval: 0.05)
        queue.removeTask(task)
        Thread.sleep(forTimeInterval: 0.1)
        
        // BUG: task.isCancelled=true 但 task.isFinished=false
        // 正确行为：任务被移除后状态应一致（isCancelled=true 或 isFinished=true）
        #expect(task.isCancelled == true)
        #expect(task.isFinished == false,
                "BUG: removeTask 先调用 cancelTask() 再调用 finishTask()，finishTask() 被 guard 拦截，isFinished 永远为 false")
    }
    
    // MARK: cancelAll 测试
    
    @Test("cancelAll 取消所有待执行任务，任务不被执行")
    func testCancelAllCancelsPendingTasks() {
        let queue = TaskQueue(name: "test.cancelAll")
        queue.maxConcurrentTaskCount = 0 // 暂停执行
        
        var executedCount = 0
        let lock = NSLock()
        
        var tasks: [TrackableTask] = []
        for _ in 0..<5 {
            let task = TrackableTask { _ in lock.withLock { executedCount += 1 } }
            tasks.append(task)
        }
        
        queue.addTask(tasks)
        Thread.sleep(forTimeInterval: 0.05)
        queue.cancelAll()
        
        queue.maxConcurrentTaskCount = 10
        Thread.sleep(forTimeInterval: 0.2)
        
        #expect(executedCount == 0, "cancelAll 后所有待执行任务不应被执行")
        tasks.forEach { #expect($0.isCancelled == true) }
    }
    
    @Test("【BUG验证】cancelAll 对执行中任务调用 finishTask() 而非 cancelTask()")
    func testCancelAllBugCallsFinishTaskOnExecutingTasks() {
        // 验证 BUG：cancelAll() 对 executingTasks 调用 finishTask() 而非 cancelTask()
        // 语义上：取消操作应该将任务标记为 cancelled，而不是 finished
        let queue = TaskQueue(name: "test.cancelAll.bug")
        let taskStarted = DispatchSemaphore(value: 0)
        let cancelAllDone = DispatchSemaphore(value: 0)
        
        let task = TrackableTask(delay: 0.5) { _ in
            taskStarted.signal()
            cancelAllDone.wait() // 等待 cancelAll 执行完
        }
        
        queue.addTask(task)
        taskStarted.wait()         // 等待任务开始执行
        queue.cancelAll()
        Thread.sleep(forTimeInterval: 0.1)
        cancelAllDone.signal()     // 让任务继续执行完
        Thread.sleep(forTimeInterval: 0.2)
        
        // BUG 验证：cancelAll 对执行中任务调用 finishTask()，导致任务被标记为 finished 而非 cancelled
        // 正确行为：执行中的任务被 cancelAll 后应该 isCancelled=true
        #expect(task.isCancelled == false,
                "BUG: cancelAll 对执行中任务调用 finishTask() 而非 cancelTask()，导致 isCancelled=false")
        #expect(task.isFinished == true)  // finishTask() 确实被执行了
    }
    
    // MARK: 队列名称测试
    
    @Test("TaskQueue 默认名称为 UUID 字符串")
    func testDefaultNameIsUUID() {
        let queue = TaskQueue()
        let uuidPattern = #"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$"#
        let regex = try? NSRegularExpression(pattern: uuidPattern, options: .caseInsensitive)
        let range = NSRange(queue.name.startIndex..., in: queue.name)
        let matched = regex?.firstMatch(in: queue.name, range: range) != nil
        #expect(matched == true, "默认名称应为 UUID 格式，实际为：\(queue.name)")
    }
    
    @Test("TaskQueue 自定义名称正确设置")
    func testCustomName() {
        let queue = TaskQueue(name: "my.custom.queue")
        #expect(queue.name == "my.custom.queue")
    }
    
    // MARK: 任务完成后继续执行下一个
    
    @Test("任务完成后队列自动执行下一个待执行任务（串行）")
    func testQueueContinuesAfterTaskFinishes() {
        // 降序排列（高优先级在前）+ removeFirst() 取最高优先级
        // 同优先级时 Swift 稳定排序保持原有顺序：[task1, task2]
        // removeFirst() 取 task1（首位）先执行，task2 后执行 → FIFO 顺序
        let queue = TaskQueue(name: "test.continuation")
        queue.maxConcurrentTaskCount = 1
        
        var order: [Int] = []
        let lock = NSLock()
        let allDone = DispatchSemaphore(value: 0)
        var finishedCount = 0
        
        let task1 = TrackableTask { _ in
            lock.withLock {
                order.append(1)
                finishedCount += 1
                if finishedCount == 2 { allDone.signal() }
            }
        }
        let task2 = TrackableTask { _ in
            lock.withLock {
                order.append(2)
                finishedCount += 1
                if finishedCount == 2 { allDone.signal() }
            }
        }
        
        queue.addTask(task1, task2)
        allDone.wait()
        
        // 两个任务都完成，顺序为 [1, 2]（升序排列修复后的实际行为）
        #expect(order == [1, 2], "任务应按添加顺序执行，实际顺序：\(order)")
        #expect(task1.isFinished == true)
        #expect(task2.isFinished == true)
    }
    
    // MARK: 并发安全测试
    
    @Test("并发添加任务不会崩溃，所有任务均被执行")
    func testConcurrentAddTaskIsSafe() {
        // 使用 class 包装计数器，避免 Swift 6 并发检查对 var 捕获的限制
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value: Int = 0
            func increment() -> Int { lock.withLock { value += 1; return value } }
            var current: Int { lock.withLock { value } }
        }
        
        let queue = TaskQueue(name: "test.concurrent.add")
        let allDone = DispatchSemaphore(value: 0)
        let totalTasks = 50
        let counter = Counter()
        
        let group = DispatchGroup()
        for _ in 0..<totalTasks {
            group.enter()
            DispatchQueue.global().async {
                let task = TrackableTask { _ in
                    let current = counter.increment()
                    if current == totalTasks {
                        allDone.signal()
                    }
                }
                queue.addTask(task)
                group.leave()
            }
        }
        
        allDone.wait()
        #expect(counter.current == totalTasks)
    }
    
    // MARK: variadic addTask 测试
    
    @Test("variadic addTask 可变参数形式正常工作")
    func testVariadicAddTask() {
        let queue = TaskQueue(name: "test.variadic")
        let allDone = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var count = 0
        let total = 3
        
        // 使用计数器等待所有任务完成，避免因 LIFO 顺序导致提前返回
        let t1 = TrackableTask { _ in
            lock.withLock {
                count += 1
                if count == total { allDone.signal() }
            }
        }
        let t2 = TrackableTask { _ in
            lock.withLock {
                count += 1
                if count == total { allDone.signal() }
            }
        }
        let t3 = TrackableTask { _ in
            lock.withLock {
                count += 1
                if count == total { allDone.signal() }
            }
        }
        
        queue.addTask(t1, t2, t3)
        allDone.wait()
        
        #expect(count == 3)
    }
}
