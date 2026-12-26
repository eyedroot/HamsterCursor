import Foundation

struct PawStroke {
  private var age = 1.0
  private var start = 0.0
  private(set) var amount = 0.0

  mutating func press() {
    age = 0
    start = amount
  }

  mutating func advance(_ dt: Double, held: Bool, reduced: Bool) {
    age += dt
    func ease(_ t: Double) -> Double {
      let x = min(1, max(0, t))
      return x * x * (3 - 2 * x)
    }
    if age < 0.115 {
      amount = start + (1 - start) * ease(age / 0.115)
    } else if age < 0.195 || held {
      amount = 1
      if held { age = min(age, 0.195) }
    } else {
      amount = 1 - ease((age - 0.195) / 0.195)
    }
    if reduced { amount = min(amount, 0.7) }
  }
}
