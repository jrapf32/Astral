import Foundation

// In-app interpretation of pixelomer's MobileGoose. Positions are in points.
struct GooseFlock {
    struct Options: Equatable {
        let count: Int
        let notes: Bool
        let pictures: Bool
        let limit: Int
    }

    struct Gift: Identifiable {
        let id = UUID()
        let picture: Bool
        let index = Int.random(in: 0..<4)
        var position: CGPoint
    }

    struct Bird {
        var position: CGPoint
        var destination: CGPoint
        var direction: CGFloat = 1
        var stride: CGFloat = 0
        var speed: CGFloat = 78
        var rest: Double = 0
        var delivery: UUID?
        var fetching = false
    }

    private(set) var birds: [Bird] = []
    private(set) var gifts: [Gift] = []
    private var nextGift = 3.0
    let options: Options
    let size: CGSize

    init(options: Options, size: CGSize) {
        self.options = options
        self.size = size
        for _ in 0..<min(5, max(1, options.count)) {
            birds.append(Bird(position: point(), destination: point()))
        }
    }

    private func point() -> CGPoint {
        let x = min(34, size.width / 2)
        let y = min(34, size.height / 2)
        return CGPoint(x: CGFloat.random(in: x...max(x, size.width - x)),
                       y: CGFloat.random(in: y...max(y, size.height - y)))
    }

    mutating func dismiss(_ id: UUID) {
        gifts.removeAll { $0.id == id }
        for i in birds.indices where birds[i].delivery == id {
            birds[i].delivery = nil
        }
    }

    mutating func advance(seconds: Double) {
        let dt = min(0.1, max(0, seconds))
        nextGift -= dt
        for i in birds.indices {
            var bird = birds[i]
            if bird.rest > 0 {
                birds[i].rest -= dt
                continue
            }
            let dx = bird.destination.x - bird.position.x
            let dy = bird.destination.y - bird.position.y
            let distance = hypot(dx, dy)
            let step = min(distance, bird.speed * CGFloat(dt))
            if distance > 0 {
                bird.position.x += dx * step / distance
                bird.position.y += dy * step / distance
                if dx != 0 { bird.direction = dx < 0 ? -1 : 1 }
                bird.stride += step / 4
            }
            if let id = bird.delivery, let index = gifts.firstIndex(where: { $0.id == id }) {
                bird.direction = -1
                gifts[index].position = CGPoint(x: bird.position.x - 76, y: bird.position.y)
            }
            if distance <= step {
                bird.delivery = nil
                bird.destination = point()
                bird.speed = Int.random(in: 0..<100) < 6 ? 234 : 78
                bird.rest = Double.random(in: 0.4...2)
                if bird.fetching {
                    bird.fetching = false
                    let y = bird.position.y
                    let gift = Gift(picture: options.pictures && (!options.notes || Bool.random()),
                                    position: CGPoint(x: -52, y: y))
                    gifts.append(gift)
                    bird.delivery = gift.id
                    bird.direction = -1
                    bird.destination = CGPoint(x: CGFloat.random(in: 140...(size.width - 34)), y: y)
                    bird.speed = 65
                    bird.rest = 0
                    nextGift = Double.random(in: 10...24)
                } else if nextGift <= 0, options.notes || options.pictures,
                          gifts.count < options.limit, size.width >= 210, size.height >= 130 {
                    bird.fetching = true
                    bird.destination = CGPoint(x: 24, y: CGFloat.random(in: 60...(size.height - 60)))
                    bird.speed = 144
                    bird.rest = 0
                    nextGift = .infinity
                }
            }
            birds[i] = bird
        }
    }
}
