// The Swift Programming Language
// https://docs.swift.org/swift-book

import Foundation

/// TaskQueue
final public class TaskQueue: NSObject, @unchecked Sendable {
    
    //  MARK: - 公开属性
    
    /// The default maximum number of tasks to invoke concurrently in a queue.
    public static let defaultMaxConcurrentTaskCount: Int = 10
    
    /// name of task queue
    public let name: String
    
    /// The maximum number of queued tasks that can run at the same time.
    public var maxConcurrentTaskCount: Int = TaskQueue.defaultMaxConcurrentTaskCount {
        didSet { flushWith(maxConcurrentTaskCount, inQueue: safeQueue) }
    }
    
    //  MARK: - 私有属性
    
    /// DispatchQoS
    private let dispatchQoS: DispatchQoS
    
    /// 安全队列
    private let safeQueue: DispatchQueue = .init(label: "TaskQueue.safeQueue", qos: .userInitiated, attributes: [.concurrent])
    
    /// 等待队列
    private var pendingTasks: Array<BaseTask> = []
    
    /// 正在执行队列
    private var executingTasks: Array<BaseTask> = []
    
    //  MARK: - 生命周期
    
    /// 构造函数
    /// - Parameters:
    ///   - name: String
    ///   - dispatchQoS: DispatchQoS
    public init(name: String = UUID().uuidString, dispatchQoS: DispatchQoS = .default) {
        self.name = name
        self.dispatchQoS = dispatchQoS
        super.init()
    }
    
    /// flushWith
    /// - Parameters:
    ///   - maxConcurrentTaskCount: Int
    ///   - safeQueue: Optional<DispatchQueue>
    private func flushWith(_ maxConcurrentTaskCount: Int, inQueue safeQueue: Optional<DispatchQueue>) {
        if let safeQueue: DispatchQueue = safeQueue {
            safeQueue.async(flags: .barrier) {[weak self] in
                guard let this = self else { return }
                this.flushWith(maxConcurrentTaskCount, inQueue: .none)
            }
        } else {
            // 清理队列
            pendingTasks.removeAll(where: { $0.isCancelled == true || $0.isFinished == true })
            executingTasks.removeAll(where: { $0.isCancelled == true || $0.isFinished == true })
            // 重新排序（降序：高优先级在前，removeFirst 取最高优先级）
            pendingTasks.sort() { $0.queuePriority > $1.queuePriority }
            // 执行任务
            while pendingTasks.isEmpty == false, executingTasks.count < maxConcurrentTaskCount {
                let task: BaseTask = pendingTasks.removeFirst()
                task.delegate = self
                executingTasks.append(task)
                DispatchQueue.global(qos: dispatchQoS.qosClass).async {
                    task.start()
                }
            }
        }
    }
    
    /// add task to queue
    /// - Parameters:
    ///   - tasks: Array<T: BaseTask>
    ///   - queuePriority: Optional<BaseTask.QueuePriority>
    public func addTask<T>(_ tasks: Array<T>, queuePriority: Optional<BaseTask.QueuePriority> = .none) where T: BaseTask {
        safeQueue.async(flags: .barrier) {[weak self] in
            guard let this = self else { return }
            if let queuePriority = queuePriority {
                tasks.forEach { $0.queuePriority = queuePriority }
            }
            this.pendingTasks.append(contentsOf: tasks)
            // flush
            this.flushWith(this.maxConcurrentTaskCount, inQueue: .none)
        }
    }
    
    /// add task
    /// - Parameters:
    ///   - task: T...
    ///   - queuePriority: Optional<BaseTask.QueuePriority>
    public func addTask<T>(_ task: T..., queuePriority: Optional<BaseTask.QueuePriority> = .none) where T: BaseTask {
        addTask(Array(task), queuePriority: queuePriority)
    }
    
    /// removeTask
    /// - Parameter task: T
    public func removeTask<T>(_ task: T) where T: BaseTask {
        safeQueue.async(flags: .barrier) {[weak self] in
            guard let this = self else { return }
            task.cancelTask()
            this.pendingTasks.removeAll(where: { $0 == task })
            task.finishTask()
            this.executingTasks.removeAll(where: { $0 == task })
            this.flushWith(this.maxConcurrentTaskCount, inQueue: .none)
        }
    }
    
    /// cancelAll
    public func cancelAll() {
        safeQueue.async(flags: .barrier) {[weak self] in
            guard let this = self else { return }
            this.pendingTasks.forEach { $0.cancelTask() }
            this.pendingTasks.removeAll()
            this.executingTasks.forEach { $0.finishTask() }
            this.executingTasks.removeAll()
        }
    }
}

//  MARK: - BaseTaskDelegate
extension TaskQueue: BaseTaskDelegate {
    
    /// cancelActionWith
    /// - Parameters:
    ///   - task: Task
    ///   - baseTask: Task
    internal func task(_ task: BaseTask, cancelActionWith baseTask: BaseTask) {
        safeQueue.async(flags: .barrier) {[weak self] in
            guard let this = self else { return }
            // 清理任务
            this.pendingTasks.removeAll(where: { $0 == baseTask })
            this.executingTasks.removeAll(where: { $0 == baseTask })
            // flush
            this.flushWith(this.maxConcurrentTaskCount, inQueue: .none)
        }
    }
    
    /// finishActionWith
    /// - Parameters:
    ///   - task: Task
    ///   - baseTask: Task
    internal func task(_ task: BaseTask, finishActionWith baseTask: BaseTask) {
        safeQueue.async(flags: .barrier) {[weak self] in
            guard let this = self else { return }
            // 清理任务
            this.pendingTasks.removeAll(where: { $0 == baseTask })
            this.executingTasks.removeAll(where: { $0 == baseTask })
            // flush
            this.flushWith(this.maxConcurrentTaskCount, inQueue: .none)
        }
    }
}
