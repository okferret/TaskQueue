//
//  BaseTask.swift
//  TaskQueue
//
//  Created by okferret on 2026/7/23.
//

import Foundation

/// BaseTaskDelegate
protocol BaseTaskDelegate: AnyObject {
    
    /// cancelActionWith
    /// - Parameters:
    ///   - task: Task
    ///   - baseTask: Task
    func task(_ task: BaseTask, cancelActionWith baseTask: BaseTask)
    
    /// finishActionWith
    /// - Parameters:
    ///   - task: Task
    ///   - baseTask: Task
    func task(_ task: BaseTask, finishActionWith baseTask: BaseTask)
}

/// Task
public class BaseTask: NSObject, @unchecked Sendable {
    
    //  MARK: - 公开属性
    
    /// 是否被取消
    public var isCancelled: Bool {
        return safeLock.withLock { _isCancelled }
    }
    
    /// 是否结束
    public var isFinished: Bool {
        return safeLock.withLock { _isFinished }
    }
    
    /// 是否正在执行
    public var isExecuting: Bool {
        return safeLock.withLock { _isExecuting }
    }
    
    /// QueuePriority
    public var queuePriority: QueuePriority = .normal
    
    /// Optional<TaskDelegate>
    internal weak var delegate: Optional<BaseTaskDelegate> = .none
    
    //  MARK: - 私有属性
    
    /// Bool
    private var _isCancelled: Bool = false
    /// Bool
    private var _isFinished: Bool = false
    /// Bool
    private var _isExecuting: Bool = false
    /// 安全队列
    private let safeLock: NSLock = .init()
    
    //  MARK: - 生命周期
    
    /// 开始任务
    public func start() {
        var sendAction: Bool = false
        safeLock.withLock {
            guard _isCancelled == false && _isFinished == false else { return }
            if _isExecuting == false {
                _isExecuting = true
                sendAction = true
            }
        }
        if sendAction == true {
            main()
        }
    }
    
    /// main
    public func main() {}
    
    /// cancel task
    public func cancel() {
        var sendAction: Bool = false
        safeLock.withLock {
            guard _isFinished == false && _isExecuting == false else { return }
            if _isCancelled == false {
                _isCancelled = true
                sendAction = true
            }
        }
        if sendAction == true {
            delegate?.task(self, cancelActionWith: self)
        }
    }
    
    /// cancel task
    internal func cancelTask() {
        safeLock.withLock {
            guard _isFinished == false && _isExecuting == false else { return }
            if _isCancelled == false {
                _isCancelled = true
            }
        }
    }
    
    /// finish task
    public func finish() {
        var sendAction: Bool = false
        safeLock.withLock {
            guard _isCancelled == false else { return  }
            if _isExecuting == true {
                _isExecuting = false
            }
            if _isFinished == false {
                _isFinished = true
                sendAction = true
            }
        }
        if sendAction == true {
            delegate?.task(self, finishActionWith: self)
        }
    }
    
    /// finish task
    internal func finishTask() {
        safeLock.withLock {
            guard _isCancelled == false else { return }
            if _isExecuting == true {
                _isExecuting = false
            }
            if _isFinished == false {
                _isFinished = true
            }
        }
    }
}

extension BaseTask {
    
    /// QueuePriority
    public struct QueuePriority: RawRepresentable, Comparable, Sendable {
        public typealias RawValue = Int
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }
        
        /// <
        /// - Parameters:
        ///   - lhs: Task.QueuePriority
        ///   - rhs: Task.QueuePriority
        /// - Returns: Bool
        public static func < (lhs: BaseTask.QueuePriority, rhs: BaseTask.QueuePriority) -> Bool {
            return lhs.rawValue < rhs.rawValue
        }

        /// Tasks receive very low priority for execution.
        public static let veryLow: QueuePriority = .init(rawValue: 1 << 1)
        /// Tasks receive low priority for execution.
        public static let low: QueuePriority = .init(rawValue: 1 << 2)
        /// Tasks receive the normal priority for execution.
        public static let normal: QueuePriority = .init(rawValue: 1 << 3)
        /// Tasks receive high priority for execution.
        public static let high: QueuePriority = .init(rawValue: 1 << 4)
        /// Tasks receive very high priority for execution.
        public static let veryHigh: QueuePriority = .init(rawValue: 1 << 5)
    }
}
