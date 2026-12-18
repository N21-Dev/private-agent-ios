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

#if DEBUG && targetEnvironment(simulator)
let sampleStorageReport = AgentSnapshot(messages: [
    AgentMessage(id: "storage-q", role: "user", content: "相册备份还有多少可用空间？"),
    AgentMessage(id: "storage-a", role: "assistant", content: """
    **存储概览**
    | 目录 | 容量 | 已用 | 可用 |
    |:---|---:|---:|---:|
    | 家庭相册（原图与视频） | 500G | 80% | 100G |
    | 旅行照片 | 120G | 50% | 60G |
    | 项目资料 | 200G | 90% | **20G** |
    | 临时文件 | 100G | 45% | 55G |
    | `archive` | 800G | 40% | 480G |
    **备份状态**
    - 相册备份已完成，原图已保留。
    """, elapsedSeconds: 3, steps: [
        RunStep(tool: "检查存储", seconds: 2, summary: "核对各目录的可用空间。", kind: "tool")
    ])
])
#endif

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
                    RunStep(tool: nil, seconds: 0, summary: "", kind: "model", milliseconds: 720),
                    RunStep(tool: nil, seconds: nil, summary: "我先查一下沿江的步行路线和返程交通。", kind: "update"),
                    RunStep(tool: "地图检索", seconds: 3, summary: "查询二沙岛、海心桥和广州塔之间的步行路线。", kind: "tool"),
                    RunStep(tool: "公交查询", seconds: 2, summary: "核对终点附近的地铁站和返程线路。", kind: "tool"),
                    RunStep(tool: nil, seconds: 6, summary: "", kind: "model", milliseconds: 6280),
                ]),
            ]
        ),
        "preview-2": AgentSnapshot(
            messages: [
                AgentMessage(id: "backup-q", role: "user", content: "整理相册之前要做哪些准备？"),
                AgentMessage(id: "backup-a", role: "assistant", content: backup),
            ]
        ),
        "preview-3": AgentSnapshot(
            messages: [
                AgentMessage(id: "note-q", role: "user", content: "今天读书时想试一种新的笔记方法。"),
                AgentMessage(id: "note-a", role: "assistant", content: notes),
            ]
        ),
    ]
}
