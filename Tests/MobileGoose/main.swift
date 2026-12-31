import Foundation

for notes in [true, false] {
    for pictures in [true, false] {
        let options = GooseFlock.Options(count: 5, notes: notes, pictures: pictures, limit: 2)
        var flock = GooseFlock(options: options, size: CGSize(width: 390, height: 770))
        for _ in 0..<6000 {
            flock.advance(seconds: 1.0 / 30)
            precondition(flock.birds.count == 5 && flock.gifts.count <= 2)
            for gift in flock.gifts {
                precondition(gift.picture ? pictures : notes)
            }
            for bird in flock.birds {
                precondition((0...390).contains(bird.position.x) && (0...770).contains(bird.position.y))
            }
        }
        precondition(flock.gifts.count == (notes || pictures ? 2 : 0))
        if let gift = flock.gifts.first {
            flock.dismiss(gift.id)
            precondition(flock.gifts.count == 1)
            for _ in 0..<3000 { flock.advance(seconds: 1.0 / 30) }
            precondition(flock.gifts.count == 2 && !flock.gifts.contains { $0.id == gift.id })
        }
    }
}
print("GooseFlock checks passed")
