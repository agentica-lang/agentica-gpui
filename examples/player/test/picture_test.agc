import {Shape} from "pkg/ui/ui"
import {Look, Scene} from "../picture"
import Picture from "../picture"

def test_goes_up_fast_and_down_slowly_and_comes_to_rest() -> Result[Void]
  loud = after(Picture.rest(), tone(3), 8)
  try Test.assert(loud.levels[3] > 0.79 and loud.levels[4] == 0.0, "#{loud.levels}")
  soft = after(loud, [], 10)
  try Test.assert(soft.levels[3] > 0.3 and soft.levels[3] < 0.6, "#{soft.levels}")
  # The mark is left over the bar, and falls too.
  try Test.assert(soft.peaks[3] > soft.levels[3] and soft.peaks[3] < loud.peaks[3], "#{soft.peaks}")
  try Test.eq(Picture.moving?(soft, false), true)
  still = after(soft, [], 80)
  try Test.eq([still.levels, still.peaks], [Picture.rest().levels, Picture.rest().peaks])
  Test.eq([Picture.moving?(still, false), Picture.moving?(still, true)], [false, false])
end

def test_waits_a_moment_for_the_sound_of_a_track_that_starts() -> Result[Void]
  try Test.eq([Picture.moving?(Picture.rest(), true), Picture.moving?(Picture.rest(), false)], [true, false])
  Test.eq(Picture.moving?(after(Picture.rest(), [], Picture.QUIET), true), false)
end

def test_draws_the_bands_in_their_places() -> Result[Void]
  scene = after(Picture.rest(), tone(20), 8)
  tall: List[Float] = []
  for shape in Picture.shapes(Look.Bars, scene).drop(1)
    case shape
      Shape.Rect(x, _, _, height, _, _) if height > 0.4 -> tall = tall.push(x)
      _ -> nil
    end
  end

  try Test.eq(tall.size, 1)
  try Test.assert(tall[0] > 0.8 and tall[0] < 0.85, "#{tall}")
  for look in [Look.Bars, Look.Rings, Look.Wave]
    try Test.assert(Picture.shapes(look, scene) != Picture.shapes(look, Picture.rest()), "#{look} does not move")
    try Test.assert(Picture.shapes(look, Picture.rest()).size > 1, "#{look} is empty at rest")
  end

  Test.eq(Picture.shapes(Look.Ribbons, scene), [])
end

def test_the_wave_has_two_equal_sides_that_end_flat() -> Result[Void]
  scene = after(Picture.rest(), List.repeat(0.4, Picture.BANDS), 8)
  waves = Picture.shapes(Look.Wave, scene).drop(1)
  for shape in waves
    case shape
      Shape.Polygon(points, _) ->
        over = (0...(points.size / 4)).to_a.map { |at| points[at * 2 + 1] }
        try Test.eq([over.first, over.last], [0.498, 0.498])
        try Test.eq(over, over.reverse)
      _ -> return error("a wave is a polygon")
    end
  end

  Test.eq(waves.size, 4)
end

private

def tone(band: Int) -> List[Float]
  (0...Picture.BANDS).to_a.map { |at| [0.0, 0.8 - (at - band).abs.to_f].max.unwrap! }
end

def after(scene: Scene, bands: List[Float], frames: Int) -> Scene
  for _ in 0...frames
    scene = Picture.moved(scene, bands)
  end

  scene
end
