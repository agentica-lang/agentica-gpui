## The 2D pictures: how they follow the sound, and their shapes. Times are in frames, some 30 a second.

import {Shape} from "pkg/ui/ui"

BANDS = 24

# The share of the way up in one frame, and the way down.
RISE = 0.6
FALL = 0.035
PEAK_FALL = 0.011

## So many frames with no sound are silence.
QUIET = 30

BACK = 0xFF0E0E16
RING_BANDS = 4

## `Ribbons` is the animation, which does not hear the sound.
enum Look
  Ribbons
  Bars
  Rings
  Wave
end

## The strength of each band as it shows, and a mark that falls after it. `quiet` counts the frames with no sound.
struct Scene
  levels: List[Float]
  peaks: List[Float]
  quiet: Int = 0
end

def rest() -> Scene = Scene(levels: List.repeat(0.0, BANDS), peaks: List.repeat(0.0, BANDS))

## The next frame, with the sound of now: up fast, and down slowly.
def moved(scene: Scene, bands: List[Float]) -> Scene
  levels: List[Float] = []
  peaks: List[Float] = []
  for band in 0...BANDS
    now = 0.0
    if band < bands.size
      now = bands[band]
    end

    before = scene.levels[band]
    level = [now, before - FALL].max.unwrap!
    if now > before
      level = before + (now - before) * RISE
    end

    levels = levels.push(level)
    peaks = peaks.push([level, scene.peaks[band] - PEAK_FALL].max.unwrap!)
  end

  quiet = scene.quiet + 1
  if sounds?(bands)
    quiet = 0
  end

  Scene(levels: levels, peaks: peaks, quiet: quiet)
end

def sounds?(bands: List[Float]) -> Bool = bands.any? { |band| band > 0.0 }

## Whether the next frame can be another one.
def moving?(scene: Scene, playing: Bool) -> Bool = sounds?(scene.peaks) or (playing and scene.quiet < QUIET)

def shapes(look: Look, scene: Scene) -> List[Shape]
  back = [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.03, BACK)]
  case look
    Look.Ribbons -> []
    Look.Bars -> back + bars(scene)
    Look.Rings -> back + rings(scene)
    Look.Wave -> back + wave(scene)
  end
end

private

TINTS = [0x8B5CFF, 0x4C8DFF, 0x22D3EE, 0x34E0A1, 0xF5D547, 0xFF7A59]

# The shade from the first tint to the last one, with an alpha from 0 to 255.
def tint(share: Float, alpha: Int) -> Int
  place = share * (TINTS.size - 1).to_f
  first = [place.floor, TINTS.size - 2].min.unwrap!
  mixed(TINTS[first], TINTS[first + 1], place - first.to_f) + alpha * 0x1000000
end

def mixed(from: Int, to: Int, share: Float) -> Int
  color = 0
  for unit in [0x10000, 0x100, 1]
    low = (from / unit) % 256
    color += (low + (((to / unit) % 256 - low).to_f * share).round) * unit
  end

  color
end

def bars(scene: Scene) -> List[Shape]
  step = 0.92 / BANDS.to_f
  floor = 0.78
  shapes: List[Shape] = []
  for band in 0...BANDS
    x = 0.04 + (band.to_f + 0.14) * step
    share = band.to_f / (BANDS - 1).to_f
    height = 0.006 + scene.levels[band] * 0.7
    if scene.peaks[band] > 0.0
      top = floor - 0.02 - scene.peaks[band] * 0.7
      shapes = shapes.push(Shape.Rect(x, top, step * 0.72, 0.008, 0.004, tint(share, 190)))
    end

    shapes = (
      shapes +
      [
        Shape.Rect(x, floor - height, step * 0.72, height, 0.008, tint(share, 255)),
        # Its light on the floor.
        Shape.Rect(x, floor + 0.012, step * 0.72, height * 0.22, 0.008, tint(share, 50)),
      ]
    )
  end

  shapes
end

# A disc for the lowest bands, and around it a ring for each four. A ring is a disc with a smaller one over it.
def rings(scene: Scene) -> List[Shape]
  count = BANDS / RING_BANDS
  shapes: List[Shape] = []
  for from_outside in 0...count
    ring = count - 1 - from_outside
    level = strongest(scene.levels, ring)
    glow = strongest(scene.peaks, ring)
    share = ring.to_f / (count - 1).to_f
    color = shade(share, 0.35 + level)
    if ring == 0
      shapes = (
        shapes +
        [
          Shape.Circle(0.5, 0.5, 0.025 + glow * 0.105, shade(share, 0.25)),
          Shape.Circle(0.5, 0.5, 0.025 + level * 0.09, color),
        ]
      )
    else
      radius = 0.09 + 0.07 * ring.to_f
      wide = 0.002 + level * 0.034
      shapes = (
        shapes +
        [
          Shape.Circle(0.5, 0.5, radius + 0.002 + glow * 0.048, shade(share, 0.25)),
          Shape.Circle(0.5, 0.5, radius + wide, color),
          Shape.Circle(0.5, 0.5, radius - wide, BACK),
        ]
      )
    end
  end

  shapes
end

# A tint over the back, with no alpha.
def shade(share: Float, strength: Float) -> Int
  mixed(BACK % 0x1000000, tint(share, 0), [strength, 1.0].min.unwrap!) + 0xFF000000
end

def strongest(levels: List[Float], ring: Int) -> Float = levels.drop(ring * RING_BANDS).take(RING_BANDS).max.unwrap!

# The low bands are in the middle, and the high ones at both sides.
def wave(scene: Scene) -> List[Shape]
  [
    Shape.Polygon(band_around(scene.peaks, 0.42), tint(0.0, 100)),
    Shape.Polygon(band_around(scene.levels, 0.42), tint(0.16, 130)),
    Shape.Polygon(band_around(scene.levels, 0.24), tint(0.36, 150)),
    Shape.Polygon(band_around(scene.levels, 0.08), 0xE0E8FBFF),
  ]
end

# The points of a shape that is as high as the levels, over and under the middle.
def band_around(levels: List[Float], height: Float) -> List[Float]
  heights = smooth(levels.reverse + levels)
  step = 1.0 / (heights.size - 1).to_f
  over: List[Float] = []
  under: List[Float] = []
  for index in 0...heights.size
    back = heights.size - 1 - index
    over = over + [index.to_f * step, 0.5 - 0.002 - heights[index] * height]
    under = under + [back.to_f * step, 0.5 + 0.002 + heights[back] * height]
  end

  over + under
end

# Four points for each one, on a curve between them, that ends at zero.
def smooth(levels: List[Float]) -> List[Float]
  ends = [0.0, 0.0, 0.0] + levels + [0.0, 0.0, 0.0]
  soft = (1...(ends.size - 1)).to_a.map { |at| (ends[at - 1] + ends[at] * 2.0 + ends[at + 1]) / 4.0 }
  points: List[Float] = []
  for at in 0...(soft.size - 1)
    for part in 0...4
      share = part.to_f / 4.0
      points = points.push(soft[at] + (soft[at + 1] - soft[at]) * share * share * (3.0 - 2.0 * share))
    end
  end

  points.push(soft.last)
end
