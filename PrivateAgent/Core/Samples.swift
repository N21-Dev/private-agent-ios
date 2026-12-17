import Foundation

// 对照 Android Samples.kt：本地预览示例会话
let sampleSessions: [AgentSession] = [
    AgentSession(id: "preview-1", title: "广州周末漫步", model: "主模型", updatedAt: "今天"),
    AgentSession(id: "preview-2", title: "家庭相册备份", model: "主模型", updatedAt: "昨天"),
    AgentSession(id: "preview-3", title: "读书摘记", model: "备用模型", updatedAt: "周一"),
]

private let walkIntro = "沿着珠江慢慢走，留一段时间给日落。"
private let walkStops: [(String, String, String)] = [
    ("16:30", "二沙岛", "从艺术公园出发，沿江往东走。"),
    ("17:30", "海心桥", "在桥边歇一会儿，等江面染上晚霞。"),
    ("18:30", "广州塔", "过桥后沿着滨江步道看灯光。"),
]

func sampleConversations() -> [String: AgentSnapshot] {
    let walk = walkIntro + "\n\n" + walkStops.map { time, name, text in
        "**\(time)  \(name)**  \n\(text)"
    }.joined(separator: "\n\n")
    let backup = "先确认**原图已备份**，再整理重复照片。\n\n1. 核对本月相册和备份中的文件数量。\n2. 随机抽几张，确认能打开原图。\n3. 把重复项单独列出来，留待确认。"
    let notes = "**今天的摘记**\n\n把读到的好问题单独记下来。过几天再读，看自己会给出什么答案。"
    return [
        "preview-1": AgentSnapshot(
            messages: [
                AgentMessage(id: "question", role: "user", content: "周末想去江边看日落，有什么路线推荐？"),
                AgentMessage(id: "river-walk", role: "assistant", content: walk, elapsedSeconds: 12, steps: [
                    RunStep(tool: "地图检索", seconds: 3, summary: "查询二沙岛、海心桥和广州塔之间的步行路线。"),
                    RunStep(tool: nil, seconds: 7, summary: "按日落时间安排停留顺序，给过桥和沿江散步留出余量。"),
                    RunStep(tool: "公交查询", seconds: 2, summary: "核对终点附近的地铁站和返程线路。"),
                ]),
            ],
            subagents: [
                Subagent(id: "g13.1", groupId: "g13", title: "筛选室内场馆", status: "running", elapsedSeconds: 18),
                Subagent(id: "g13.2", groupId: "g13", title: "查找返程地铁站", status: "completed", elapsedSeconds: 12, report: "可以从广州塔站乘坐地铁 3 号线返程。"),
            ]
        ),
        "preview-2": AgentSnapshot(
            messages: [
                AgentMessage(id: "backup-q", role: "user", content: "整理相册之前要做哪些准备？"),
                AgentMessage(id: "backup-a", role: "assistant", content: backup),
            ],
            subagents: []
        ),
        "preview-3": AgentSnapshot(
            messages: [
                AgentMessage(id: "note-q", role: "user", content: "今天读书时想试一种新的笔记方法。"),
                AgentMessage(id: "note-a", role: "assistant", content: notes),
            ],
            subagents: []
        ),
    ]
}
