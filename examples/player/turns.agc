## Which track comes after which.

enum Repeat
  Off
  All
  One
end

## `seed` is for the next deal.
struct Deal
  ids: List[Int]
  seed: Int
end

## All of them once, in an order that the seed gives.
def shuffled(ids: List[Int], seed: Int) -> Deal
  cards: List[Card] = []
  for id in ids
    seed = (seed * 1_103_515_245 + 12_345) % 2_147_483_648
    cards = cards.push(Card(key: seed, id: id))
  end

  Deal(ids: cards.sort_by { |card| card.key }.map { |card| card.id }, seed: seed)
end

## The one `step` places after `current`, or the first one when `current` is not there. With `around` the first one comes
## after the last.
def neighbour(ids: List[Int], current: Int, step: Int, around: Bool) -> Optional[Int]
  return none if ids.empty?

  case ids.find_index { |id| id == current }
    some(at) if around -> some(ids[(at + step + ids.size) % ids.size])
    some(at) if at + step >= 0 and at + step < ids.size -> some(ids[at + step])
    none if step > 0 -> some(ids.first)
    _ -> none
  end
end

private

struct Card
  key: Int
  id: Int
end
