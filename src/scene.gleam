import gleam/bool
import gleam/deque
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/result
import gleam/set.{type Set}
import iv.{type Array}
import lottie/internal/affine.{type Affine}
import lottie/internal/count.{type MutableCounter}
import lottie/internal/id
import lottie/internal/math
import lottie/internal/port_graph.{type PortGraph}
import lottie/internal/runtime
import lustre
import lustre/attribute.{type Attribute}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg

//TODO: this probably (definitely) needs to store the asset dictionary on it
pub type Scene {
  // Scene(allocator: id.Allocator, layers: List(Layer))
  Scene(dependency_graph: DependencyGraph, layers: Dict(Int, Nil))
}

//the property values here probably need to be flexible so that a float property can connect to a vector property or something
//an adapter abstraction could also be useful
pub type DependencyGraph {
  //NOTE: for now static layers will be *unconditionally* added to the graph
  //they need to be evaluated and the performance impact is minimal
  //since realistically it doesnt change how fast the topological sort runs
  DependencyGraph(graph: PortGraph)
}

pub type Evaluation {
  Evaluation(
    values: Dict(port_graph.Port, PropertyValue),
    // precomps: Dict(Int, Evaluation),
    layers: Dict(Int, EvaluatedLayer),
  )
}

pub type LayerTree {
  //TODO: can prob make this a tagged union where a normal layer has 1 id
  // and a group has a list of ids idk
  LayerTree(layers: List(Int))
}

//TODO: need a separate id allocator just for assets
// compositions, video files, sound files, etc
pub type Asset {
  CompositionAsset(Composition)
}

pub type EvaluatedLayer {
  EvaluatedRectangle(
    transform: Affine,
    opacity: Float,
    size: Vector2,
    corner_radius: Float,
    fill: EvaluatedShapeFill,
  )
  EvaluatedPrecomposition(
    transform: Affine,
    opacity: Float,
    reference_id: Int,
    layers: Dict(Int, EvaluatedLayer),
  )
}

pub type EvaluatedShapeFill {
  EvaluatedShapeFill(visible: Bool, color: Color)
}

// pub type LayerNode {
//   ShapeNode(ShapeNode)
//   PreCompositionNode(PreComposition)
// }

// pub type Drawable {
//   CompositionDrawable(PreComposition)
//   ShapeDrawable(Shape)
// }

//NOTE: this has to be opaque, holds all the internals
pub opaque type Composition {
  Composition(
    width: Float,
    height: Float,
    dependency_graph: DependencyGraph,
    layer_tree: LayerTree,
    // layer_tree: Dict(Int, List(Int)),
    static_values: Dict(port_graph.Port, PropertyValue),
    nodes: Dict(Int, DependencyNode),
    external_node_id: Int,
    counter: MutableCounter,
    // TODO: each comp needs a 1 to many of itself to all its precomps
    // if a comp adds a new override this must be reflected in all precomps
    // precomps: Set(Int),
  )
}

pub type PreComposition {
  PreComposition(
    parent_transform: AffineProperty,
    local_transform: TransformProperty,
    world_transform: AffineProperty,
    opacity: ScalarProperty,
    reference_id: Int,
    overrides: VariadicProperty,
  )
}

pub type ShapeNode {
  RectangleNode(Rectangle)
}

pub type Rectangle {
  Rectangle(
    parent_transform: AffineProperty,
    local_transform: TransformProperty,
    /// readonly
    world_transform: AffineProperty,
    opacity: ScalarProperty,
    size: VectorProperty,
    corner_radius: ScalarProperty,
    fill: ShapeFill,
  )
}

pub type AffineProperty {
  AffineProperty(port: port_graph.Port)
}

pub type TransformProperty {
  TransformProperty(
    anchor_point: VectorProperty,
    position: VectorProperty,
    rotation: ScalarProperty,
    scale: VectorProperty,
    skew: ScalarProperty,
    skew_axis: ScalarProperty,
  )
}

pub type ShapeFill {
  //TODO: if this is for the node no reason for visible to be here
  // since it's only useful to the rendering phase
  ShapeFill(visible: Bool, color: ColorProperty)
}

//NOTE: maybe the rule for utility nodes can be "they compute a value and they have 1 output which is the node itself"
pub type UtilityNode {
  Fill(color: ColorProperty)
  Math(
    left: ScalarProperty,
    operator: Nil,
    right: ScalarProperty,
    result: ScalarProperty,
  )
  AnimationControlNode(AnimationControl)
}

pub type AnimationControl {
  AnimationControl(time: ScalarProperty, track: Track, result: ScalarProperty)
}

//TODO: needs to have a builder api or something
pub type Track {
  Track(first: Keyframe, rest: List(Keyframe))
}

pub opaque type TrackBuilder {
  TrackBuilder(first: Keyframe, rest: List(Keyframe))
}

pub fn new_track(first: Keyframe) -> TrackBuilder {
  TrackBuilder(first:, rest: [])
}

pub fn add_keyframe(builder: TrackBuilder, keyframe: Keyframe) -> TrackBuilder {
  TrackBuilder(..builder, rest: [keyframe, ..builder.rest])
}

pub fn build_track(builder: TrackBuilder) -> Track {
  let assert [first, ..rest] =
    [builder.first, ..builder.rest]
    |> list.sort(fn(a, b) { float.compare(a.time, b.time) })
  Track(first:, rest:)
}

pub type Keyframe {
  Keyframe(
    time: Float,
    value: Float,
    hold: Bool,
    // easing from previous to current keyframe
    in_tangent: Easing,
    // easing from current to next keyframe
    out_tangent: Easing,
  )
}

pub fn new_keyframe(at time: Float, value value: Float) -> Keyframe {
  Keyframe(
    time:,
    value:,
    hold: False,
    in_tangent: Easing(1.0, 1.0),
    out_tangent: Easing(0.0, 0.0),
  )
}

pub fn keyframe_hold(keyframe: Keyframe) -> Keyframe {
  Keyframe(..keyframe, hold: True)
}

pub fn keyframe_ease_in(keyframe: Keyframe, x: Float, y: Float) -> Keyframe {
  Keyframe(..keyframe, in_tangent: Easing(x:, y:))
}

pub fn keyframe_ease_out(keyframe: Keyframe, x: Float, y: Float) -> Keyframe {
  Keyframe(..keyframe, out_tangent: Easing(x: float.clamp(x, 0.0, 1.0), y:))
}

///TODO: doc comment
/// x is the time component, y is the value component
pub type Easing {
  Easing(
    // time component, clamped between 0-1
    x: Float,
    // value component, 0-1 but allowed to overshoot beyond the range for bouncy effects
    y: Float,
  )
}

fn value_at_time(track: Track, time: Float) -> Float {
  find_value_at_time_loop(track.first, track.rest, time)
}

fn find_value_at_time_loop(
  start: Keyframe,
  rest: List(Keyframe),
  time: Float,
) -> Float {
  use <- bool.guard(start.time >=. time, return: start.value)

  case rest {
    [end, ..rest] ->
      case end.time >. time {
        True -> {
          use <- bool.guard(start.hold, return: start.value)

          let x = { time -. start.time } /. { end.time -. start.time }
          //TODO: make sure the tangents are correct
          let y = scalar_ease(x, start.out_tangent, end.in_tangent)

          let value = scalar_lerp(y, start.value, end.value)
          value
        }
        False -> find_value_at_time_loop(end, rest, time)
      }
    [] -> start.value
  }
}

fn scalar_lerp(t: Float, a: Float, b: Float) -> Float {
  t *. { b -. a } +. a
}

fn scalar_ease(x: Float, out_tangent: Easing, in_tangent: Easing) -> Float {
  let t = newton_raphson(x, out_tangent.x, in_tangent.x)
  cubic_bezier(t, out_tangent.y, in_tangent.y)
}

fn newton_raphson(x: Float, a0: Float, a1: Float) -> Float {
  // x itself is a reasonable initial guess for t
  newton_raphson_loop(x, x, a0, a1, 0)
}

fn newton_raphson_loop(
  x: Float,
  t: Float,
  a0: Float,
  a1: Float,
  i: Int,
) -> Float {
  let max_iterations = 8
  let epsilon = 0.0001

  case i >= max_iterations {
    True -> t
    False -> {
      let fx = cubic_bezier(t, a0, a1) -. x

      case float.absolute_value(fx) <. epsilon {
        True -> t
        False -> {
          let dfx = cubic_bezier_derivative(t, a0, a1)

          case float.absolute_value(dfx) <. 0.000001 {
            // derivative too flat, bail out to avoid a huge/unstable step
            True -> t
            False -> {
              let t1 = t -. fx /. dfx
              newton_raphson_loop(x, t1, a0, a1, i + 1)
            }
          }
        }
      }
    }
  }
}

fn cubic_bezier_derivative(t: Float, a0: Float, a1: Float) -> Float {
  let mt = 1.0 -. t

  { 3.0 *. mt *. mt *. a0 }
  +. { 6.0 *. mt *. t *. { a1 -. a0 } }
  +. { 3.0 *. t *. t *. { 1.0 -. a1 } }
}

//TODO: default to 0 and 1 for easing and have all 4 params
fn cubic_bezier(t: Float, a0: Float, a1: Float) -> Float {
  let t2 = t *. t
  let t3 = t2 *. t
  let mt = 1.0 -. t

  { 3.0 *. mt *. mt *. t *. a0 } +. { 3.0 *. mt *. t2 *. a1 } +. t3
}

//TODO: comp width, comp height, math utility result, string length, world_transform, etc
// some properties can only drive, not be driven
pub type ReadonlyProperty

pub type ScalarProperty {
  ScalarProperty(port: port_graph.Port)
}

pub type VectorProperty {
  VectorProperty(x: ScalarProperty, y: ScalarProperty)
}

pub type VariadicProperty {
  //TODO: replace array with list
  // there is no operation that requires random accessing
  VariadicProperty(ports: Array(port_graph.Port))
}

//TODO: rgba -> red, green, blue, alpha
pub type ColorProperty {
  ColorProperty(
    r: ScalarProperty,
    g: ScalarProperty,
    b: ScalarProperty,
    a: ScalarProperty,
  )
}

//TODO: each color component should be a port
pub type Color {
  Color(r: Float, g: Float, b: Float, a: Float)
}

const zero_color = Color(r: 0.0, g: 0.0, b: 0.0, a: 0.0)

fn color_to_css(color: Color) -> String {
  let Color(r:, g:, b:, a:) = color
  "rgb("
  <> float.to_string(r *. 255.0)
  <> " "
  <> float.to_string(g *. 255.0)
  <> " "
  <> float.to_string(b *. 255.0)
  <> " / "
  <> float.to_string(a)
  <> ")"
}

pub type Vector2 {
  Vector2(x: Float, y: Float)
}

//NOTE: some properties are not keyframeable, like noise type or input shapes
// some properties are also not inputtable

//TODO: need to change to port value since value mappings happen at a port level
// for example not sure if theres a reason to have a color -> colorvalue mapping
// if it can instead be represented as r -> scalar, g -> scalar, etc

// scalar -> text is valid, text -> scalar is not valid
pub type PropertyValue {
  ScalarValue(Float)
  TextValue(String)
  AffineValue(Affine)
  // VectorValue(Vector2)
  // ColorValue(Color)
}

// NOTE: there can be n adapters for an input value but only 1 for an output value
// like a float can technically map to both a vector and a color
// therefore it's the job of the output to provide the adapter for the input its trying to connect to
// like if rotation is trying to connect to position and fill color, it would provide scalar_to_vector and scalar_to_color respectively
// i believe it has to be like this since data flows downstream, but maybe it could be the other way around where each store an adapter respectively
// you also technically dont need to store it, could just call a top level function when needed i suppose, similar to the interpolator in `lottie.gleam`.
pub type Adapter(input, output) {
  Adapter(map: fn(input) -> output)
}

const float_to_vector = Adapter(map_float_to_vector)

fn map_float_to_vector(value: Float) -> Vector2 {
  Vector2(value, value)
}

//NOTE: from the duplicator shape layer we can deduce that a singular attribute in special circumstances can have N inputs

pub fn main() -> Nil {
  // let counter = count.new()

  // let subcomp_external_node_id = count.next(counter)
  // let external_rotation = new_port(counter, subcomp_external_node_id)
  // let external_fill_red = new_port(counter, subcomp_external_node_id)
  // let external_fill_green = new_port(counter, subcomp_external_node_id)
  // let external_fill_blue = new_port(counter, subcomp_external_node_id)
  // let external_fill_alpha = new_port(counter, subcomp_external_node_id)
  // let external_node =
  //   Externals(
  //     composition_frame: ScalarProperty(new_port(
  //       counter,
  //       subcomp_external_node_id,
  //     )),
  //     composition_width: ScalarProperty(new_port(
  //       counter,
  //       subcomp_external_node_id,
  //     )),
  //     composition_height: ScalarProperty(new_port(
  //       counter,
  //       subcomp_external_node_id,
  //     )),
  //     overrides: VariadicProperty(
  //       iv.from_list([
  //         external_rotation,
  //         external_fill_red,
  //         external_fill_green,
  //         external_fill_blue,
  //         external_fill_alpha,
  //       ]),
  //     ),
  //   )

  // // let #(sub_comp_id, allocator) = id.next(allocator)
  // let sub_comp_id = count.next(counter)
  // // should contain an external node with the rectangle fill color override
  // // that connects to the rectangle's fill color property
  // let sub_comp =
  //   Composition(
  //     width: 100.0,
  //     height: 100.0,
  //     layer_tree: LayerTree(layers: []),
  //     dependency_graph: DependencyGraph(port_graph.new()),
  //     static_values: dict.new(),
  //     nodes: dict.new(),
  //     external_node_id: subcomp_external_node_id,
  //     counter:,
  //   )

  // // let #(rectangle_id, allocator) = id.next(allocator)
  // let rectangle_id = count.next(counter)
  // let rectangle =
  //   RectangleNode(
  //     parent_transform: new_affine_property(counter, rectangle_id),
  //     local_transform: new_transform_property(counter, rectangle_id),
  //     world_transform: new_affine_property(counter, rectangle_id),
  //     opacity: new_scalar_property(counter, rectangle_id),
  //     size: new_vector_property(counter, rectangle_id),
  //     corner_radius: new_scalar_property(counter, rectangle_id),
  //     fill: ShapeFill(
  //       visible: True,
  //       color: new_color_property(counter, rectangle_id),
  //     ),
  //   )

  // let subcomp_port_graph =
  //   port_graph.new()
  //   |> port_graph.insert(rectangle_id)
  //   |> port_graph.insert(subcomp_external_node_id)
  //   |> port_graph.connect(
  //     from: external_rotation,
  //     to: rectangle.local_transform.rotation.port,
  //   )
  //   |> port_graph.connect(
  //     from: external_fill_red,
  //     to: rectangle.fill.color.r.port,
  //   )
  //   |> port_graph.connect(
  //     from: external_fill_green,
  //     to: rectangle.fill.color.g.port,
  //   )
  //   |> port_graph.connect(
  //     from: external_fill_blue,
  //     to: rectangle.fill.color.b.port,
  //   )
  //   |> port_graph.connect(
  //     from: external_fill_alpha,
  //     to: rectangle.fill.color.a.port,
  //   )

  // let sub_comp_layer_tree = LayerTree(layers: [rectangle_id])

  // let sub_comp_static_values =
  //   dict.from_list([
  //     #(rectangle.parent_transform.port, AffineValue(affine.identity)),

  //     #(rectangle.local_transform.skew_axis.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.anchor_point.x.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.anchor_point.y.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.position.x.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.position.y.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.scale.x.port, ScalarValue(1.0)),
  //     #(rectangle.local_transform.scale.y.port, ScalarValue(1.0)),
  //     #(rectangle.local_transform.skew.port, ScalarValue(0.0)),
  //     #(rectangle.local_transform.skew_axis.port, ScalarValue(0.0)),

  //     #(rectangle.opacity.port, ScalarValue(1.0)),
  //     #(rectangle.size.x.port, ScalarValue(20.0)),
  //     #(rectangle.size.y.port, ScalarValue(20.0)),
  //   ])

  // let sub_comp_nodes =
  //   dict.from_list([
  //     #(subcomp_external_node_id, ExternalNode(external_node)),
  //     #(
  //       rectangle_id,
  //       LayerNode(DrawableLayer(ShapeDrawable(RectangleShape(rectangle)))),
  //     ),
  //   ])

  // let sub_comp =
  //   Composition(
  //     ..sub_comp,
  //     layer_tree: sub_comp_layer_tree,
  //     dependency_graph: DependencyGraph(subcomp_port_graph),
  //     static_values: sub_comp_static_values,
  //     nodes: sub_comp_nodes,
  //     external_node_id: subcomp_external_node_id,
  //   )

  // // source

  // let counter = count.new()
  // let source_comp_external_node_id = count.next(counter)
  // let source_comp_external_node =
  //   Externals(
  //     composition_frame: ScalarProperty(new_port(
  //       counter,
  //       source_comp_external_node_id,
  //     )),
  //     composition_width: ScalarProperty(new_port(
  //       counter,
  //       source_comp_external_node_id,
  //     )),
  //     composition_height: ScalarProperty(new_port(
  //       counter,
  //       source_comp_external_node_id,
  //     )),
  //     overrides: VariadicProperty(iv.new()),
  //   )

  // // let #(source_comp_id, allocator) = id.next(allocator)
  // let source_comp_id = count.next(counter)
  // let source_comp =
  //   Composition(
  //     width: 500.0,
  //     height: 500.0,
  //     layer_tree: LayerTree(layers: []),
  //     dependency_graph: DependencyGraph(port_graph.new()),
  //     static_values: dict.new(),
  //     nodes: dict.new(),
  //     external_node_id: source_comp_external_node_id,
  //     counter:,
  //   )

  // let precomp1_id = count.next(counter)
  // // connections have to be made from the source comp to the overrides
  // // even if there are no connections, the ports have to exist for static values
  // let precomp1_rectangle_rotation = new_port(counter, precomp1_id)
  // let precomp1_fill_red = new_port(counter, precomp1_id)
  // let precomp1_fill_green = new_port(counter, precomp1_id)
  // let precomp1_fill_blue = new_port(counter, precomp1_id)
  // let precomp1_fill_alpha = new_port(counter, precomp1_id)
  // let precomp1 =
  //   PreComposition(
  //     parent_transform: new_affine_property(counter, precomp1_id),
  //     local_transform: new_transform_property(counter, precomp1_id),
  //     world_transform: new_affine_property(counter, precomp1_id),
  //     opacity: new_scalar_property(counter, precomp1_id),
  //     reference_id: sub_comp_id,
  //     overrides: VariadicProperty(
  //       iv.from_list([
  //         precomp1_rectangle_rotation,
  //         precomp1_fill_red,
  //         precomp1_fill_green,
  //         precomp1_fill_blue,
  //         precomp1_fill_alpha,
  //       ]),
  //     ),
  //   )

  // let precomp2_id = count.next(counter)
  // // connections have to be made from the source comp to the overrides
  // // even if there are no connections, the ports have to exist for static values
  // let precomp2_rectangle_rotation = new_port(counter, precomp2_id)
  // let precomp2_fill_red = new_port(counter, precomp2_id)
  // let precomp2_fill_green = new_port(counter, precomp2_id)
  // let precomp2_fill_blue = new_port(counter, precomp2_id)
  // let precomp2_fill_alpha = new_port(counter, precomp2_id)
  // let precomp2 =
  //   PreComposition(
  //     parent_transform: new_affine_property(counter, precomp2_id),
  //     local_transform: new_transform_property(counter, precomp2_id),
  //     world_transform: new_affine_property(counter, precomp2_id),
  //     opacity: new_scalar_property(counter, precomp2_id),
  //     reference_id: sub_comp_id,
  //     overrides: VariadicProperty(
  //       iv.from_list([
  //         precomp2_rectangle_rotation,
  //         precomp2_fill_red,
  //         precomp2_fill_green,
  //         precomp2_fill_blue,
  //         precomp2_fill_alpha,
  //       ]),
  //     ),
  //   )

  // // let #(fill_utility_id, allocator) = id.next(allocator)
  // let fill_utility_id = count.next(counter)
  // let fill_utility = Fill(color: new_color_property(counter, fill_utility_id))

  // let source_comp_port_graph =
  //   port_graph.new()
  //   |> port_graph.insert(source_comp_external_node_id)
  //   |> port_graph.insert(fill_utility_id)
  //   |> port_graph.insert(precomp1_id)
  //   |> port_graph.insert(precomp2_id)
  //   |> port_graph.connect(
  //     from: source_comp_external_node.composition_frame.port,
  //     to: precomp2_rectangle_rotation,
  //   )
  //   |> port_graph.connect(
  //     from: fill_utility.color.r.port,
  //     to: precomp2_fill_red,
  //   )
  //   |> port_graph.connect(
  //     from: fill_utility.color.g.port,
  //     to: precomp2_fill_green,
  //   )
  //   |> port_graph.connect(
  //     from: fill_utility.color.b.port,
  //     to: precomp2_fill_blue,
  //   )
  //   |> port_graph.connect(
  //     from: fill_utility.color.a.port,
  //     to: precomp2_fill_alpha,
  //   )

  // let source_comp_layer_tree = LayerTree(layers: [precomp1_id, precomp2_id])

  // let source_comp_static_values =
  //   dict.from_list([
  //     #(fill_utility.color.r.port, ScalarValue(0.0)),
  //     #(fill_utility.color.g.port, ScalarValue(1.0)),
  //     #(fill_utility.color.b.port, ScalarValue(0.0)),
  //     #(fill_utility.color.a.port, ScalarValue(1.0)),

  //     #(precomp1_rectangle_rotation, ScalarValue(10.0)),
  //     #(precomp1_fill_red, ScalarValue(1.0)),
  //     #(precomp1_fill_green, ScalarValue(0.0)),
  //     #(precomp1_fill_blue, ScalarValue(0.0)),
  //     #(precomp1_fill_alpha, ScalarValue(1.0)),

  //     #(precomp1.local_transform.position.x.port, ScalarValue(200.0)),
  //     #(precomp1.local_transform.position.y.port, ScalarValue(200.0)),

  //     #(precomp2.local_transform.position.x.port, ScalarValue(350.0)),
  //     #(precomp2.local_transform.position.y.port, ScalarValue(350.0)),

  //     #(precomp1.opacity.port, ScalarValue(1.0)),
  //     #(precomp2.opacity.port, ScalarValue(1.0)),
  //   ])

  // let source_comp_nodes =
  //   dict.from_list([
  //     #(source_comp_external_node_id, ExternalNode(source_comp_external_node)),
  //     #(fill_utility_id, LayerNode(UtilityLayer(fill_utility))),
  //     #(precomp1_id, LayerNode(DrawableLayer(CompositionDrawable(precomp1)))),
  //     #(precomp2_id, LayerNode(DrawableLayer(CompositionDrawable(precomp2)))),
  //   ])

  // let source_comp =
  //   Composition(
  //     ..source_comp,
  //     layer_tree: source_comp_layer_tree,
  //     dependency_graph: DependencyGraph(source_comp_port_graph),
  //     static_values: source_comp_static_values,
  //     nodes: source_comp_nodes,
  //   )

  // let assets =
  //   dict.from_list([
  //     #(source_comp_id, CompositionAsset(source_comp)),
  //     #(sub_comp_id, CompositionAsset(sub_comp)),
  //   ])

  // let externals =
  //   dict.from_list([
  //     #(external_node.composition_frame.port, ScalarValue(0.0)),
  //     #(external_node.composition_width.port, ScalarValue(source_comp.width)),
  //     #(external_node.composition_height.port, ScalarValue(source_comp.height)),
  //   ])

  // echo source_comp_external_node_id as "source comp external node id"
  // echo #("fill utility id", fill_utility_id)
  // echo #("precomp 1 id", precomp1_id)
  // echo #("precomp 2 id", precomp2_id)

  // let evaluation = evaluate(source_comp, assets, externals)

  // echo evaluation.layers

  // let frame = render(source_comp, assets, evaluation.layers)

  let app = lustre.application(init:, update:, view:)
  let assert Ok(_) = lustre.start(app, onto: "#app", with: Nil)

  Nil
}

pub type Model {
  Model(composition: Composition, time: Float)
}

pub type Message {
  Ticked(dt: Float)
}

fn init(_args: Nil) -> #(Model, Effect(Message)) {
  #(Model(composition: keyframe_animation(), time: 0.0), runtime.start(Ticked))
}

fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    Ticked(dt:) -> {
      let model = Model(..model, time: model.time +. dt)
      #(model, effect.none())
    }
  }
}

fn view(model: Model) -> Element(Message) {
  run(model.composition, dict.new(), current_time: model.time)
}

fn spinny_animation() -> Composition {
  let #(externals, composition) = new_composition(width: 500.0, height: 500.0)

  let #(red_rect, composition) = add_rectangle(composition)
  let #(blue_rect, composition) = add_rectangle(composition)

  let composition =
    composition
    // red rectangle
    |> set_vector(red_rect.size, Vector2(100.0, 100.0))
    |> set_vector(red_rect.local_transform.position, Vector2(100.0, 200.0))
    |> set_color(red_rect.fill.color, Color(r: 1.0, g: 0.0, b: 0.0, a: 1.0))
    // blue rectangle
    |> set_vector(blue_rect.size, Vector2(100.0, 100.0))
    |> set_vector(blue_rect.local_transform.position, Vector2(300.0, 200.0))
    |> set_color(blue_rect.fill.color, Color(r: 0.0, g: 0.0, b: 1.0, a: 1.0))
    // connections
    |> connect_scalar(
      from: externals.composition_time,
      to: red_rect.local_transform.rotation,
    )
    |> connect_scalar(
      from: red_rect.local_transform.rotation,
      to: blue_rect.local_transform.position.y,
    )

  composition
}

fn keyframe_animation() -> Composition {
  let #(externals, composition) = new_composition(width: 500.0, height: 500.0)

  let #(rect, composition) = add_rectangle(composition)

  let track =
    new_track(
      new_keyframe(at: 0.0, value: 0.0) |> keyframe_ease_out(0.333, 0.0),
    )
    |> add_keyframe(
      new_keyframe(at: 1.0, value: math.pi() *. 1.0)
      |> keyframe_ease_in(0.667, 1.0),
    )
    |> build_track

  let #(control, composition) = add_animation_control(composition, track)

  let composition =
    composition
    // rect
    |> set_vector(rect.size, Vector2(100.0, 100.0))
    |> set_vector(rect.local_transform.position, Vector2(100.0, 200.0))
    |> set_color(rect.fill.color, Color(r: 1.0, g: 0.0, b: 0.0, a: 1.0))
    // connections
    |> connect_scalar(from: externals.composition_time, to: control.time)
    |> connect_scalar(from: control.result, to: rect.local_transform.rotation)

  composition
}

//caller interface WIP
pub fn run(
  composition: Composition,
  assets: Dict(Int, Asset),
  current_time current_time: Float,
) -> Element(Message) {
  let assert Ok(ExternalNode(Externals(
    composition_time:,
    composition_width:,
    composition_height:,
    ..,
  ))) = dict.get(composition.nodes, composition.external_node_id)

  let external_values =
    dict.from_list([
      #(composition_time.port, ScalarValue(current_time)),
      #(composition_width.port, ScalarValue(composition.width)),
      #(composition_height.port, ScalarValue(composition.height)),
    ])

  let evaluation = evaluate(composition, assets, external_values)
  render(composition, assets, evaluation.layers)
}

pub fn new_composition(
  width width: Float,
  height height: Float,
) -> #(Externals, Composition) {
  let counter = count.new()
  let external_node_id = count.next(counter)

  let externals =
    Externals(
      composition_time: new_scalar_property(counter, external_node_id),
      composition_width: new_scalar_property(counter, external_node_id),
      composition_height: new_scalar_property(counter, external_node_id),
      overrides: VariadicProperty(ports: iv.new()),
    )

  let dependency_graph =
    DependencyGraph(port_graph.new() |> port_graph.insert(external_node_id))

  let composition =
    Composition(
      width:,
      height:,
      layer_tree: LayerTree(layers: []),
      dependency_graph:,
      static_values: dict.new(),
      nodes: dict.from_list([#(external_node_id, ExternalNode(externals))]),
      external_node_id:,
      counter:,
    )

  #(externals, composition)
}

pub fn add_rectangle(composition: Composition) -> #(Rectangle, Composition) {
  let id = count.next(composition.counter)

  let rectangle =
    Rectangle(
      parent_transform: new_affine_property(composition.counter, id),
      local_transform: new_transform_property(composition.counter, id),
      world_transform: new_affine_property(composition.counter, id),
      opacity: new_scalar_property(composition.counter, id),
      size: new_vector_property(composition.counter, id),
      corner_radius: new_scalar_property(composition.counter, id),
      fill: ShapeFill(
        visible: True,
        color: new_color_property(composition.counter, id),
      ),
    )

  let composition = {
    let layer_tree = LayerTree(layers: [id, ..composition.layer_tree.layers])
    let dependency_graph =
      DependencyGraph(port_graph.insert(composition.dependency_graph.graph, id))
    let nodes =
      dict.insert(composition.nodes, id, ShapeNode(RectangleNode(rectangle)))

    Composition(..composition, layer_tree:, dependency_graph:, nodes:)
  }

  #(rectangle, composition)
}

pub fn add_animation_control(
  composition: Composition,
  track: Track,
) -> #(AnimationControl, Composition) {
  let id = count.next(composition.counter)

  let control =
    AnimationControl(
      time: new_scalar_property(composition.counter, id),
      track:,
      result: new_scalar_property(composition.counter, id),
    )

  let composition = {
    let dependency_graph =
      DependencyGraph(port_graph.insert(composition.dependency_graph.graph, id))
    let nodes =
      dict.insert(
        composition.nodes,
        id,
        UtilityNode(AnimationControlNode(control)),
      )

    Composition(..composition, dependency_graph:, nodes:)
  }

  #(control, composition)
}

pub fn set_color(
  composition: Composition,
  property: ColorProperty,
  value: Color,
) -> Composition {
  composition
  |> set_scalar(property.r, value.r)
  |> set_scalar(property.g, value.g)
  |> set_scalar(property.b, value.b)
  |> set_scalar(property.a, value.a)
}

pub fn set_vector(
  composition: Composition,
  property: VectorProperty,
  value: Vector2,
) -> Composition {
  composition
  |> set_scalar(property.x, value.x)
  |> set_scalar(property.y, value.y)
}

pub fn set_scalar(
  composition: Composition,
  property: ScalarProperty,
  value: Float,
) -> Composition {
  let static_values =
    dict.insert(composition.static_values, property.port, ScalarValue(value))
  Composition(..composition, static_values:)
}

pub fn connect_vector(
  composition: Composition,
  from output: VectorProperty,
  to input: VectorProperty,
) -> Composition {
  composition
  |> connect_scalar(output.x, input.x)
  |> connect_scalar(output.y, input.y)
}

pub fn connect_scalar(
  composition: Composition,
  from output: ScalarProperty,
  to input: ScalarProperty,
) -> Composition {
  let dependency_graph =
    DependencyGraph(port_graph.connect(
      composition.dependency_graph.graph,
      from: output.port,
      to: input.port,
    ))

  Composition(..composition, dependency_graph:)
}

fn new_affine_property(counter: MutableCounter, node: Int) -> AffineProperty {
  AffineProperty(new_port(counter, node))
}

fn new_transform_property(
  counter: MutableCounter,
  node: Int,
) -> TransformProperty {
  TransformProperty(
    anchor_point: new_vector_property(counter, node),
    position: new_vector_property(counter, node),
    rotation: new_scalar_property(counter, node),
    scale: new_vector_property(counter, node),
    skew: new_scalar_property(counter, node),
    skew_axis: new_scalar_property(counter, node),
  )
}

fn new_color_property(counter: MutableCounter, node: Int) -> ColorProperty {
  ColorProperty(
    r: new_scalar_property(counter, node),
    g: new_scalar_property(counter, node),
    b: new_scalar_property(counter, node),
    a: new_scalar_property(counter, node),
  )
}

fn new_vector_property(counter: MutableCounter, node: Int) -> VectorProperty {
  VectorProperty(
    x: new_scalar_property(counter, node),
    y: new_scalar_property(counter, node),
  )
}

fn new_scalar_property(counter: MutableCounter, node: Int) -> ScalarProperty {
  ScalarProperty(new_port(counter, node))
}

fn new_port(counter: MutableCounter, node: Int) -> port_graph.Port {
  port_graph.Port(node:, id: count.next(counter))
}

//TODO: too many groups for some reason + red rect getting clipped
//TODO: start thinking about duplicator/noise/etc context and how it will integrate with the current system
//TODO: decide what i want to do with parenting

//TODO: figure out how to represent "readonly" properties that can only be set by the runtime not by the user

//TODO: 0,0 should be the center of the comp
//TODO: 0,0 should be the center of all shapes anchor points (for rotation and whatnot)
fn render(
  composition: Composition,
  assets: Dict(Int, Asset),
  layers: Dict(Int, EvaluatedLayer),
) -> Element(Message) {
  html.svg(
    [
      attribute.width(float.truncate(composition.width)),
      attribute.height(float.truncate(composition.height)),
      // attribute.attribute("viewBox", "0 0 100 100"),
    ],
    // [
    //   svg.rect([
    //     attribute.width(float.truncate(100.0)),
    //     attribute.height(float.truncate(100.0)),
    //     attribute.attribute(
    //       "fill",
    //       color_to_css(Color(r: 1.0, g: 0.0, b: 0.0, a: 1.0)),
    //     ),
    //   ]),
    // ],
    list.map(composition.layer_tree.layers, fn(id) {
      case dict.get(layers, id) {
        Ok(layer) -> render_layer(layer, assets)
        Error(_) -> element.none()
      }
      // render_layer(id, composition, assets, layers)
    })
      //NOTE: PURELY FOR DEVELOPMENT PURPOSES
      |> list.prepend(
        svg.rect([
          attribute.attribute("width", "100%"),
          attribute.attribute("height", "100%"),
          attribute.attribute("fill", "rgb(169 169 169 / 0.2)"),
        ]),
      ),
  )
}

fn render_layer(
  layer: EvaluatedLayer,
  // composition: Composition,
  assets: Dict(Int, Asset),
  // layers: Dict(Int, EvaluatedLayer),
) -> Element(Message) {
  svg.g(
    [
      affine_to_attribute(layer.transform),
      attribute.attribute("opacity", float.to_string(layer.opacity)),
    ],
    [
      case layer {
        EvaluatedRectangle(size:, corner_radius:, fill:, ..) -> {
          svg.rect([
            attribute.width(float.truncate(size.x)),
            attribute.height(float.truncate(size.y)),
            case fill.visible {
              True -> attribute.attribute("fill", color_to_css(fill.color))
              False -> attribute.none()
            },
          ])
        }
        EvaluatedPrecomposition(reference_id:, layers:, ..) -> {
          let assert Ok(CompositionAsset(subcomp)) =
            dict.get(assets, reference_id)

          render(subcomp, assets, layers)
        }
      },
    ],
  )
}

// fn render_layer(
//   id: Int,
//   composition: Composition,
//   assets: Dict(Int, Asset),
//   layers: Dict(Int, EvaluatedLayer),
// ) -> Element(Message) {
//   let layer_element = case dict.get(layers, id) {
//     Ok(layer) ->
//       svg.g(
//         [
//           affine_to_attribute(layer.transform),
//           attribute.attribute("opacity", float.to_string(layer.opacity)),
//         ],
//         [
//           case layer {
//             EvaluatedRectangle(size:, corner_radius:, fill:, ..) -> {
//               svg.rect([
//                 attribute.width(float.truncate(size.x)),
//                 attribute.height(float.truncate(size.y)),
//                 case fill.visible {
//                   True -> attribute.attribute("fill", color_to_css(fill.color))
//                   False -> attribute.none()
//                 },
//               ])
//             }
//             EvaluatedPrecomposition(reference_id:, layers:, ..) -> {
//               let assert Ok(CompositionAsset(subcomp)) =
//                 dict.get(assets, reference_id)

//               echo #(id, layers)
//               render(subcomp, assets, layers)
//             }
//           },
//         ],
//       )
//     Error(_) -> panic as "layer does not exist in composition"
//   }

//   let children_element = case
//     dict.get(composition.layer_tree.id_to_children, id)
//   {
//     Ok(children) ->
//       list.map(children, fn(id) {
//         render_layer(id, composition, assets, layers)
//       })
//       |> element.fragment
//     Error(_) -> element.none()
//   }

//   svg.g([], [layer_element, children_element])
// }

fn affine_to_attribute(affine: Affine) -> Attribute(message) {
  let value =
    "matrix("
    <> float.to_string(affine.a)
    <> " "
    <> float.to_string(affine.b)
    <> " "
    <> float.to_string(affine.c)
    <> " "
    <> float.to_string(affine.d)
    <> " "
    <> float.to_string(affine.e)
    <> " "
    <> float.to_string(affine.f)
    <> ")"

  attribute.attribute("transform", value)
}

//TODO: realistically i can collapse all the "layer" variants into this top level dependency node type
// the only argument for grouping them would be for layers or something so that they can all share the same de-duplicated resolution logic
// would only need to resolve parent_transform, local_transform, and world_transform once instesad of duplicating it across all branches
pub type DependencyNode {
  // ExternalNode(externals: Set(port_graph.Port))
  // externals can be current frame, width, height
  // mouse position, audio level, etc
  ExternalNode(Externals)
  ShapeNode(ShapeNode)
  PreCompositionNode(PreComposition)
  // LayerNode(LayerNode)
  UtilityNode(UtilityNode)
}

pub type Externals {
  Externals(
    composition_time: ScalarProperty,
    composition_width: ScalarProperty,
    composition_height: ScalarProperty,
    overrides: VariadicProperty,
  )
}

// fill layer color outputs to shape 1 and shape 2 color input
// shape 1 rotation outputs to shape 2 rotation input
// shape 2 cannot be evaluated until both fill and shape 1 are evaluated

//NOTE: evaluation is *pull-based*, a driven node resolves its value by doing a lookup on the parent's value in the key-value mapping

//IMPORTANT NOTE: driver is just a static property that happens to have inputs its outputting to
// need to look and see if theres a tangible benefit to have a separate static dictionary

//TODO: this should take in a composition not a dependency graph
//TODO: could do some type of use + callback magic to not have to pass the dependency graph + evaluation into every resolve call
//TODO: figure out why connections dont work if a static value isnt explicitly sent on the output
fn evaluate(
  composition: Composition,
  assets: Dict(Int, Asset),
  //TODO: should this be an array?
  external_values: Dict(port_graph.Port, PropertyValue),
  // eval: Evaluation,
) -> Evaluation {
  let assert Ok(ordering) = port_graph.sort(composition.dependency_graph.graph)

  // echo ordering

  // let evaluation = list.fold(ordering, from: )
  // let evaluation =
  //   Evaluation(values: composition.static_values, precomps: dict.new())
  let evaluation =
    Evaluation(layers: dict.new(), values: composition.static_values)

  let evaluation =
    list.fold(ordering, from: evaluation, with: fn(evaluation, id) {
      case dict.get(composition.nodes, id) {
        Ok(node) ->
          case node {
            ExternalNode(..) -> {
              let values =
                dict.merge(into: evaluation.values, from: external_values)
              Evaluation(..evaluation, values:)
            }
            ShapeNode(shape) ->
              case shape {
                RectangleNode(Rectangle(
                  parent_transform:,
                  local_transform:,
                  world_transform:,
                  size:,
                  corner_radius:,
                  opacity:,
                  fill:,
                )) -> {
                  let #(parent_transform, evaluation) =
                    resolve_affine(
                      parent_transform,
                      affine.identity,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let #(local_transform, evaluation) =
                    resolve_transform(
                      local_transform,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let #(world_transform, evaluation) = {
                    let value =
                      affine.multiply(parent_transform, local_transform)
                    let evaluation =
                      Evaluation(
                        ..evaluation,
                        values: dict.insert(
                          evaluation.values,
                          world_transform.port,
                          AffineValue(value),
                        ),
                      )

                    #(value, evaluation)
                  }

                  let #(opacity, evaluation) =
                    resolve_scalar(
                      opacity,
                      1.0,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let #(size, evaluation) =
                    resolve_vector(
                      size,
                      Vector2(0.0, 0.0),
                      composition.dependency_graph,
                      evaluation,
                    )

                  let #(corner_radius, evaluation) =
                    resolve_scalar(
                      corner_radius,
                      0.0,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let #(color, evaluation) =
                    resolve_color(
                      fill.color,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let rectangle =
                    EvaluatedRectangle(
                      transform: world_transform,
                      opacity:,
                      size:,
                      corner_radius:,
                      fill: EvaluatedShapeFill(visible: fill.visible, color:),
                    )

                  Evaluation(
                    ..evaluation,
                    layers: dict.insert(evaluation.layers, id, rectangle),
                  )
                }
              }
            PreCompositionNode(PreComposition(
              parent_transform:,
              local_transform:,
              world_transform:,
              opacity:,
              reference_id:,
              overrides: precomp_overrides,
            )) -> {
              let assert Ok(CompositionAsset(subcomp)) =
                dict.get(assets, reference_id)
                as "precomp reference id does not point to a valid comp"
              let assert Ok(ExternalNode(Externals(
                composition_time:,
                composition_width:,
                composition_height:,
                overrides: external_overrides,
              ))) = dict.get(subcomp.nodes, subcomp.external_node_id)
                as "external node could not be found in the subcomp's node registry"

              // pull in all precomp override values before transferring them over to the subcomp
              let evaluation =
                iv.fold(
                  precomp_overrides.ports,
                  from: evaluation,
                  with: fn(acc, port) {
                    resolve_any(port, composition.dependency_graph, acc)
                  },
                )

              let time_value = case
                dict.get(evaluation.values, composition_time.port)
              {
                Ok(ScalarValue(value)) -> ScalarValue(value)
                _ -> ScalarValue(0.0)
              }

              let builtins =
                dict.from_list([
                  #(composition_time.port, time_value),
                  #(composition_width.port, ScalarValue(subcomp.width)),
                  #(composition_height.port, ScalarValue(subcomp.height)),
                ])

              assert iv.size(precomp_overrides.ports)
                == iv.size(external_overrides.ports)
                as "overrides and externals must be same size"
              let external_values =
                iv.zip(precomp_overrides.ports, external_overrides.ports)
                |> iv.fold(from: builtins, with: fn(acc, pair) {
                  let #(precomp_override, external_override) = pair

                  // issue is that if an override has a vector source when it's a scalar
                  // that's obviously a problem that needs to be resolved since at call time any port can connect to any other port
                  case dict.get(evaluation.values, precomp_override) {
                    Ok(value) -> dict.insert(acc, external_override, value)
                    Error(_) -> acc
                  }
                })
              let precomp_evaluation =
                evaluate(subcomp, assets, external_values)

              let #(parent_transform, evaluation) =
                resolve_affine(
                  parent_transform,
                  affine.identity,
                  composition.dependency_graph,
                  evaluation,
                )

              let #(local_transform, evaluation) =
                resolve_transform(
                  local_transform,
                  composition.dependency_graph,
                  evaluation,
                )

              let #(world_transform, evaluation) = {
                let value = affine.multiply(parent_transform, local_transform)
                let evaluation =
                  Evaluation(
                    ..evaluation,
                    values: dict.insert(
                      evaluation.values,
                      world_transform.port,
                      AffineValue(value),
                    ),
                  )

                #(value, evaluation)
              }

              let #(opacity, evaluation) =
                resolve_scalar(
                  opacity,
                  1.0,
                  composition.dependency_graph,
                  evaluation,
                )

              let evaluated_precomp =
                EvaluatedPrecomposition(
                  transform: world_transform,
                  opacity:,
                  reference_id:,
                  layers: precomp_evaluation.layers,
                )

              Evaluation(
                ..evaluation,
                layers: dict.insert(evaluation.layers, id, evaluated_precomp),
              )
              // Evaluation(
              //   ..evaluation,
              //   precomps: dict.insert(
              //     evaluation.precomps,
              //     id,
              //     precomp_evaluation,
              //   ),
              // )
            }
            UtilityNode(node) ->
              case node {
                Fill(color:) -> {
                  let #(_, evaluation) =
                    resolve_color(
                      color,
                      composition.dependency_graph,
                      evaluation,
                    )

                  evaluation
                }
                Math(left:, operator:, right:, result:) -> todo
                AnimationControlNode(AnimationControl(time:, track:, result:)) -> {
                  let #(time, evaluation) =
                    resolve_scalar(
                      time,
                      0.0,
                      composition.dependency_graph,
                      evaluation,
                    )

                  let value = value_at_time(track, time)

                  let evaluation =
                    Evaluation(
                      ..evaluation,
                      values: dict.insert(
                        evaluation.values,
                        result.port,
                        ScalarValue(value),
                      ),
                    )

                  evaluation
                }
              }
          }

        Error(Nil) -> {
          panic as "node doesnt exist in comp"
          // evaluation
        }
      }
    })

  evaluation
}

fn resolve(
  dependency_graph: DependencyGraph,
  values: Dict(port_graph.Port, PropertyValue),
  port: port_graph.Port,
) -> PropertyValue {
  todo
}

fn resolve_any(
  port: port_graph.Port,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> Evaluation {
  case port_graph.output(dependency_graph.graph, port) {
    Ok(source) ->
      case dict.get(evaluation.values, source) {
        Ok(value) ->
          Evaluation(
            ..evaluation,
            values: dict.insert(evaluation.values, port, value),
          )
        Error(_) -> evaluation
      }
    Error(_) -> evaluation
  }
}

fn resolve_color(
  color: ColorProperty,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> #(Color, Evaluation) {
  let #(r, evaluation) =
    resolve_scalar(color.r, 0.0, dependency_graph, evaluation)
  let #(g, evaluation) =
    resolve_scalar(color.g, 0.0, dependency_graph, evaluation)
  let #(b, evaluation) =
    resolve_scalar(color.b, 0.0, dependency_graph, evaluation)
  let #(a, evaluation) =
    resolve_scalar(color.a, 1.0, dependency_graph, evaluation)

  #(Color(r:, g:, b:, a:), evaluation)
}

fn resolve_transform(
  transform: TransformProperty,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> #(Affine, Evaluation) {
  let #(anchor_point, evaluation) =
    resolve_vector(
      transform.anchor_point,
      Vector2(0.0, 0.0),
      dependency_graph,
      evaluation,
    )

  let #(position, evaluation) =
    resolve_vector(
      transform.position,
      Vector2(0.0, 0.0),
      dependency_graph,
      evaluation,
    )

  let #(rotation, evaluation) =
    resolve_scalar(transform.rotation, 0.0, dependency_graph, evaluation)

  let #(scale, evaluation) =
    resolve_vector(
      transform.scale,
      Vector2(1.0, 1.0),
      dependency_graph,
      evaluation,
    )

  let #(skew, evaluation) =
    resolve_scalar(transform.skew, 0.0, dependency_graph, evaluation)

  let #(skew_axis, evaluation) =
    resolve_scalar(transform.skew_axis, 0.0, dependency_graph, evaluation)

  let affine =
    affine.translation(-1.0 *. anchor_point.x, -1.0 *. anchor_point.y)
    |> affine.multiply(affine.scaling(scale.x, scale.y), _)
    |> fn(aff) {
      case skew {
        0.0 -> aff
        skew -> affine.multiply(affine.skew(skew, skew_axis), aff)
      }
    }
    |> affine.multiply(affine.rotation(rotation), _)
    |> affine.multiply(affine.translation(position.x, position.y), _)

  #(affine, evaluation)
}

fn resolve_vector(
  vector: VectorProperty,
  default_value: Vector2,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> #(Vector2, Evaluation) {
  let #(x, evaluation) =
    resolve_scalar(vector.x, default_value.x, dependency_graph, evaluation)
  let #(y, evaluation) =
    resolve_scalar(vector.y, default_value.y, dependency_graph, evaluation)

  #(Vector2(x:, y:), evaluation)
}

fn resolve_affine(
  affine: AffineProperty,
  default_value: Affine,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> #(Affine, Evaluation) {
  case port_graph.output(dependency_graph.graph, affine.port) {
    Ok(source) -> {
      let value = case dict.get(evaluation.values, source) {
        Ok(AffineValue(value)) -> value
        _ -> default_value
      }

      let evaluation =
        Evaluation(
          ..evaluation,
          values: dict.insert(
            evaluation.values,
            affine.port,
            AffineValue(value),
          ),
        )

      #(value, evaluation)
    }
    // static
    Error(_) -> {
      let value = case dict.get(evaluation.values, affine.port) {
        Ok(AffineValue(value)) -> value
        _ -> default_value
      }

      #(value, evaluation)
    }
  }
}

fn resolve_scalar(
  scalar: ScalarProperty,
  default_value: Float,
  dependency_graph: DependencyGraph,
  evaluation: Evaluation,
) -> #(Float, Evaluation) {
  case port_graph.output(dependency_graph.graph, scalar.port) {
    Ok(source) -> {
      let value = case dict.get(evaluation.values, source) {
        Ok(ScalarValue(value)) -> value
        _ -> default_value
      }

      let evaluation =
        Evaluation(
          ..evaluation,
          values: dict.insert(
            evaluation.values,
            scalar.port,
            ScalarValue(value),
          ),
        )

      #(value, evaluation)
    }
    // static
    Error(_) -> {
      let value = case dict.get(evaluation.values, scalar.port) {
        Ok(ScalarValue(value)) -> value
        _ -> default_value
      }

      #(value, evaluation)
    }
  }
}

// fn resolve_scalar(
//   dependency_graph: DependencyGraph,
//   key_to_value: Dict(port_graph.Port, PropertyValue),
//   property: Property(Float),
//   default_value: Float,
// ) -> #(Float, Dict(port_graph.Port, PropertyValue)) {
//   let key = case dict.get(dependency_graph.graph.inputs, property.key) {
//     // driven
//     Ok(source) -> source
//     // driver
//     Error(Nil) -> property.key
//   }

//   let value = case dict.get(key_to_value, key) {
//     Ok(ScalarValue(value)) -> value
//     _ -> default_value
//   }

//   // unconditionally insert, doesn't really matter even if it's a static/driver property
//   #(value, dict.insert(key_to_value, property.key, ScalarValue(value)))
// }

fn get_color(
  key_to_value: Dict(port_graph.Port, PropertyValue),
  property: ColorProperty,
) -> Result(Color, Nil) {
  todo
  // case dict.get(key_to_value, property.key) {
  //   Ok(value) ->
  //     case value {
  //       ColorValue(value) -> Ok(value)
  //       _ -> Error(Nil)
  //     }
  //   Error(Nil) -> Error(Nil)
  // }
}
