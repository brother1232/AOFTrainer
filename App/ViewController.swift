import UIKit
import ReplayKit

enum Theme {
    static let bg = UIColor(red: 13 / 255, green: 17 / 255, blue: 23 / 255, alpha: 1)
    static let card = UIColor(red: 22 / 255, green: 27 / 255, blue: 34 / 255, alpha: 1)
    static let line = UIColor(red: 48 / 255, green: 54 / 255, blue: 61 / 255, alpha: 1)
    static let text = UIColor(red: 230 / 255, green: 237 / 255, blue: 243 / 255, alpha: 1)
    static let dim = UIColor(red: 139 / 255, green: 148 / 255, blue: 158 / 255, alpha: 1)
    static let red = UIColor(red: 229 / 255, green: 72 / 255, blue: 77 / 255, alpha: 1)
    static let green = UIColor(red: 126 / 255, green: 231 / 255, blue: 135 / 255, alpha: 1)
    static let amber = UIColor(red: 210 / 255, green: 153 / 255, blue: 34 / 255, alpha: 1)
}

final class ViewController: UIViewController {

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let statusCard = UIView()
    private let statusLabel = UILabel()
    private let detailLabel = UILabel()
    private let oppStack = UIStackView()
    private var ticker: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        title = "AOF 助手"
        navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: Theme.text]
        navigationController?.navigationBar.tintColor = Theme.text
        navigationController?.navigationBar.barStyle = .black
        navigationController?.navigationBar.isTranslucent = false
        navigationController?.navigationBar.barTintColor = Theme.bg

        build()
        let dir = SharedStore.dataDir()
        Opponents.shared.configure(directory: dir)
        if SharedStore.hasGroup {
            HandLog.configure(directory: dir)
        }

        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: UIApplication.willEnterForegroundNotification,
                                               object: nil)
        ticker = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit { ticker?.invalidate() }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    // MARK: - 界面

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32)
        ])

        stack.addArrangedSubview(makeStatusCard())
        stack.addArrangedSubview(makeStartCard())
        stack.addArrangedSubview(sectionTitle("使用步骤"))
        stack.addArrangedSubview(makeStepsCard())
        stack.addArrangedSubview(sectionTitle("对手排行 · 谁在用错误策略"))
        stack.addArrangedSubview(makeOppCard())
        stack.addArrangedSubview(makeActionRow())
        stack.addArrangedSubview(makeLimitsCard())
    }

    private func makeStatusCard() -> UIView {
        statusCard.backgroundColor = Theme.card
        statusCard.layer.cornerRadius = 14

        statusLabel.text = "○ 未启动"
        statusLabel.textColor = Theme.dim
        statusLabel.font = .systemFont(ofSize: 17, weight: .semibold)

        detailLabel.text = "点下面的按钮开始"
        detailLabel.textColor = Theme.dim
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.numberOfLines = 0

        let v = UIStackView(arrangedSubviews: [statusLabel, detailLabel])
        v.axis = .vertical
        v.spacing = 6
        v.translatesAutoresizingMaskIntoConstraints = false
        statusCard.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: statusCard.topAnchor, constant: 14),
            v.leadingAnchor.constraint(equalTo: statusCard.leadingAnchor, constant: 14),
            v.trailingAnchor.constraint(equalTo: statusCard.trailingAnchor, constant: -14),
            v.bottomAnchor.constraint(equalTo: statusCard.bottomAnchor, constant: -14)
        ])
        return statusCard
    }

    private func makeStartCard() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14

        let picker = RPSystemBroadcastPickerView(frame: .zero)
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.preferredExtension = Bundle.main.bundleIdentifier.map { $0 + ".broadcast" }
        picker.showsMicrophoneButton = false
        for sub in picker.subviews {
            if let b = sub as? UIButton {
                b.tintColor = Theme.red
                b.setImage(UIImage(systemName: "record.circle.fill"), for: .normal)
            }
        }

        let title = UILabel()
        title.text = "开始录屏识别"
        title.textColor = Theme.text
        title.font = .systemFont(ofSize: 16, weight: .semibold)

        let sub = UILabel()
        sub.text = "点右边的红点，在系统弹窗里选「AOF 助手」，然后点「开始直播」"
        sub.textColor = Theme.dim
        sub.font = .systemFont(ofSize: 11)
        sub.numberOfLines = 0

        let col = UIStackView(arrangedSubviews: [title, sub])
        col.axis = .vertical
        col.spacing = 4

        let row = UIStackView(arrangedSubviews: [col, picker])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            picker.widthAnchor.constraint(equalToConstant: 54),
            picker.heightAnchor.constraint(equalToConstant: 54)
        ])
        return card
    }

    private func makeStepsCard() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        let v = UIStackView()
        v.axis = .vertical
        v.spacing = 10
        v.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(v)

        let steps = [
            ("1", "点上面那个红点，确认系统弹窗里选的是「AOF 助手」，点「开始直播」"),
            ("2", "回到 WePoker 坐下打牌，画中画小窗会自动出现"),
            ("3", "小窗上就是建议：位置、手牌、胜率、全下还是弃牌，不用点任何东西")
        ]
        for (n, t) in steps {
            v.addArrangedSubview(stepRow(n, t))
        }
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            v.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            v.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            v.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func stepRow(_ n: String, _ text: String) -> UIView {
        let badge = UILabel()
        badge.text = n
        badge.textAlignment = .center
        badge.textColor = Theme.red
        badge.font = .systemFont(ofSize: 13, weight: .bold)
        badge.backgroundColor = Theme.red.withAlphaComponent(0.15)
        badge.layer.cornerRadius = 11
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.widthAnchor.constraint(equalToConstant: 22).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let lab = UILabel()
        lab.text = text
        lab.textColor = Theme.text
        lab.font = .systemFont(ofSize: 13)
        lab.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [badge, lab])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 10
        return row
    }

    private func makeOppCard() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14

        oppStack.axis = .vertical
        oppStack.spacing = 10
        oppStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(oppStack)
        NSLayoutConstraint.activate([
            oppStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            oppStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            oppStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            oppStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func makeActionRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.distribution = .fillEqually

        row.addArrangedSubview(actionButton("同步排行", #selector(syncTapped)))
        row.addArrangedSubview(actionButton("导出 CSV", #selector(exportTapped)))
        row.addArrangedSubview(actionButton("清空", #selector(clearTapped)))
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return row
    }

    private func actionButton(_ t: String, _ sel: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(t, for: .normal)
        b.setTitleColor(Theme.text, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        b.backgroundColor = Theme.card
        b.layer.cornerRadius = 10
        b.addTarget(self, action: sel, for: .touchUpInside)
        return b
    }

    private func makeLimitsCard() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14

        let l = UILabel()
        l.text = """
        说明
        · 悬浮窗是系统画中画，可拖动、可放大，点「全屏」能看清
        · 认牌靠牌角字形，3/4/8 没有真实样本，偶尔会错；卡片显示「?」时以你看到的为准
        · 只统计对手的下手频率，不读他的底牌
        · 样本少于 30 手时排行会跳，50~100 手才稳
        · 数据存在本机，删 App 就没了
        """
        l.textColor = Theme.dim
        l.font = .systemFont(ofSize: 11)
        l.numberOfLines = 0
        l.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(l)
        NSLayoutConstraint.activate([
            l.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            l.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            l.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            l.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func sectionTitle(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.textColor = Theme.dim
        l.font = .systemFont(ofSize: 12, weight: .medium)
        return l
    }

    // MARK: - 刷新

    @objc private func refresh() {
        let s = SharedStore.readState()
        if s.running {
            statusLabel.text = "● 运行中"
            statusLabel.textColor = Theme.green
            var parts: [String] = []
            if !s.handText.isEmpty {
                parts.append("\(s.posText) · \(s.handText)")
                parts.append(String(format: "胜率 %.1f%%  EV %+.2f", s.eq * 100, s.ev))
                if !s.actionText.isEmpty { parts.append(s.actionText) }
            } else {
                parts.append("等牌局中…")
            }
            if s.hands > 0 { parts.append("已记录 \(s.hands) 手") }
            detailLabel.text = parts.joined(separator: "   ")
            detailLabel.textColor = Theme.text
        } else {
            statusLabel.text = "○ 未启动"
            statusLabel.textColor = Theme.dim
            detailLabel.text = s.hands > 0
                ? "上次录屏记录了 \(s.hands) 手。重新点红点即可继续。"
                : "点上面的红点开始。"
            detailLabel.textColor = Theme.dim
        }
        refreshOpps()
    }

    private func refreshOpps() {
        let rank = Opponents.shared.ranking()
        oppStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if rank.isEmpty {
            let tip = UILabel()
            tip.text = SharedStore.hasGroup
                ? "还没有数据。开始录屏后，每打完一手会自动记一次。"
                : "还没有数据。\n没有用付费开发者账号时，App 和录屏扩展不共享存储：排行请用下方「同步排行」从剪贴板导入（扩展每 15 秒会写一次）。"
            tip.textColor = Theme.dim
            tip.font = .systemFont(ofSize: 12)
            tip.numberOfLines = 0
            oppStack.addArrangedSubview(tip)
            return
        }

        var i = 0
        for o in rank.prefix(8) {
            i += 1
            oppStack.addArrangedSubview(oppRow(i, o))
        }
        if rank.count > 8 {
            let more = UILabel()
            more.text = "还有 \(rank.count - 8) 个…（导出 CSV 看全部）"
            more.textColor = Theme.dim
            more.font = .systemFont(ofSize: 11)
            oppStack.addArrangedSubview(more)
        }
    }

    private func oppRow(_ i: Int, _ o: Opp) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10

        let rank = UILabel()
        rank.text = "\(i)"
        rank.textColor = i == 1 ? Theme.red : Theme.dim
        rank.font = .systemFont(ofSize: 15, weight: i == 1 ? .bold : .regular)
        rank.textAlignment = .center
        rank.widthAnchor.constraint(equalToConstant: 18).isActive = true

        let name = UILabel()
        name.text = o.display()
        name.textColor = Theme.text
        name.font = .systemFont(ofSize: 14, weight: .medium)

        let meta = UILabel()
        meta.text = "\(o.hands) 手 · \(Leak.verdict(o.hands, o.n, o.k))"
        meta.textColor = Theme.dim
        meta.font = .systemFont(ofSize: 10)

        let col = UIStackView(arrangedSubviews: [name, meta])
        col.axis = .vertical
        col.spacing = 2

        let val = UILabel()
        val.text = String(format: "%+.1f", -o.bb100())
        let loss = -o.bb100()
        val.textColor = loss <= 0 ? Theme.red : Theme.green
        val.font = .systemFont(ofSize: 16, weight: .semibold)
        val.textAlignment = .right

        let unit = UILabel()
        unit.text = "bb/百手"
        unit.textColor = Theme.dim
        unit.font = .systemFont(ofSize: 9)

        let vcol = UIStackView(arrangedSubviews: [val, unit])
        vcol.axis = .vertical
        vcol.alignment = .trailing
        vcol.spacing = 0

        row.addArrangedSubview(rank)
        row.addArrangedSubview(col)
        row.addArrangedSubview(vcol)
        col.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    // MARK: - 动作

    @objc private func syncTapped() {
        if SharedStore.importFromPasteboard() {
            Opponents.shared.reload()
            refreshOpps()
            alert("已同步", "从剪贴板导入了对手数据。")
        } else {
            alert("剪贴板里没有数据",
                  "如果用的是免费签名，App 和录屏扩展不共享存储。\n\n做法：先回到游戏让悬浮窗刷新一次，再切回这里点同步；或直接看悬浮窗上「最差」那一行。\n\n（用付费开发者账号并在 Xcode 里打开 App Groups 后，两边会自动共享。）")
        }
    }

    @objc private func exportTapped() {
        let csv = Opponents.shared.exportCsv()
        if Opponents.shared.count == 0 {
            alert("还没有数据", "先打几手再来导出。")
            return
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("aof_opponents.csv")
        try? csv.data(using: .utf8)?.write(to: tmp)
        let ac = UIActivityViewController(activityItems: [tmp], applicationActivities: nil)
        present(ac, animated: true)
    }

    @objc private func clearTapped() {
        let a = UIAlertController(title: "清空对手库？", message: "所有对手的统计都会删掉，不能恢复。",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel))
        a.addAction(UIAlertAction(title: "清空", style: .destructive) { _ in
            Opponents.shared.clear()
            self.refreshOpps()
        })
        present(a, animated: true)
    }

    private func alert(_ t: String, _ m: String) {
        let a = UIAlertController(title: t, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }
}
