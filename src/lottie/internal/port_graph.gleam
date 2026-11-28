import gleam/bool
import gleam/deque.{type Deque}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}
import lottie/internal/count.{type MutableCounter}

//TODO: phantom types for topological sort
pub type Sorted

//TODO: phantom types for topological sort
pub type Unsorted

//TODO: I think a good api to disallow construction of invalid (cyclic) graphs would be to have the user
// create an intermediate builder that is a description of the graph they want to create. then the operation that transforms
// the builder into the actual graph can return Result(PortGraph, Nil). that way the user can never get back an invalid port graph.
// only thing id need to figure out is how *safe* operations on an already constructed graph would work.
pub opaque type PortGraph {
  PortGraph(
    nodes: Set(Int),
    // input to output
    inputs: Dict(Int, Int),
    // output to set of inputs
    outputs: Dict(Int, Set(Int)),
    port_id_to_node: Dict(Int, Int),
  )
}

//TODO: phantom types to force caller order on connect()
pub type Input

pub type Output

//TODO: just make slot an int, no reason for a generic
// pub type Port {
//   Port(id: Int, slot: Int)
// }

pub type Port {
  Port(node: Int, id: Int)
}

pub type Endpoint {
  Endpoint(node: Int, port: Port)
}

pub fn new() -> PortGraph {
  PortGraph(
    nodes: set.new(),
    port_id_to_node: dict.new(),
    inputs: dict.new(),
    outputs: dict.new(),
  )
}

pub fn insert(graph: PortGraph, node: Int) -> PortGraph {
  PortGraph(..graph, nodes: set.insert(graph.nodes, node))
}

// pub fn connect1(
//   graph: PortGraph,
//   source source: Int,
//   from output: Port,
//   sink sink: Int,
//   to input: Port,
// ) -> PortGraph {
//   todo
// }

//TODO: handle the same port id being connected with a different node id
// port ids are unique and can only be associated with ONE node id
// connect Port(A, 1) to Port(B, 2)
// connect Port(C, 1) to Port(B, 2)

//TODO: handle connection cycles
// Example: 1A -> 2Y, 2Y -> 3Z, 3Z -> 1A
pub fn connect(
  graph: PortGraph,
  from output: Port,
  to input: Port,
) -> PortGraph {
  // case dict.get(graph.port_to_node, output) {
  //   Ok(node) -> todo
  //   Error(Nil) -> todo
  // }

  //TODO: make these guards work with new graph topology
  // cannot connect to a port on the same node
  // use <- bool.guard(output.id == input.id, return: graph)
  // output's node does not exist in the graph
  // use <- bool.guard(!set.contains(graph.nodes, output.id), return: graph)
  // input's node does not exist in the graph
  // use <- bool.guard(!set.contains(graph.nodes, input.id), return: graph)

  // connection exists from output 1A to 2Y
  // new connection tries to go from 1B to 2Y
  // need to remove 2Y from 1A's output set and insert into 1B's output set

  //connection already exists, need to remove the old one so i can add the new one
  case dict.get(graph.inputs, input.id) {
    Ok(old_output) if old_output != output.id -> {
      let inputs = dict.insert(graph.inputs, input.id, output.id)

      let outputs = case dict.get(graph.outputs, old_output) {
        Ok(input_ports) -> {
          let input_ports = set.delete(input_ports, input.id)
          case set.is_empty(input_ports) {
            True -> dict.delete(graph.outputs, old_output)
            False -> dict.insert(graph.outputs, old_output, input_ports)
          }
        }
        Error(Nil) -> graph.outputs
      }

      let outputs =
        dict.upsert(outputs, output.id, fn(port_inputs) {
          case port_inputs {
            option.Some(port_inputs) -> set.insert(port_inputs, input.id)
            option.None -> set.new() |> set.insert(input.id)
          }
        })

      let port_id_to_node =
        graph.port_id_to_node
        |> dict.insert(output.id, output.node)
        |> dict.insert(input.id, input.node)

      PortGraph(..graph, inputs:, outputs:, port_id_to_node:)
    }
    _ -> {
      let inputs = dict.insert(graph.inputs, input.id, output.id)
      let outputs =
        dict.upsert(graph.outputs, output.id, fn(port_inputs) {
          case port_inputs {
            option.Some(port_inputs) -> set.insert(port_inputs, input.id)
            option.None -> set.new() |> set.insert(input.id)
          }
        })
      let port_id_to_node =
        graph.port_id_to_node
        |> dict.insert(output.id, output.node)
        |> dict.insert(input.id, input.node)
      PortGraph(..graph, inputs:, outputs:, port_id_to_node:)
    }
  }
}

pub fn disconnect(graph: PortGraph, input: Port) -> PortGraph {
  todo
}

// pub fn connect(
//   graph: PortGraph(slot, value),
//   input: PortKey,
//   output: PortKey,
// ) -> PortGraph(slot, value) {
//   todo
// }

pub fn output(graph: PortGraph, input: Port) -> Result(Port, Nil) {
  use id <- result.try(dict.get(graph.inputs, input.id))
  use node <- result.try(dict.get(graph.port_id_to_node, id))

  Ok(Port(node:, id:))
}

pub fn sort(graph: PortGraph) -> Result(List(Int), Nil) {
  // predecessors maps each node to the set of nodes that comes before it; "who do i depend on?"
  // successors maps each node to the set of nodes that come after it; "who depends on me?"
  let #(predecessors, successors) =
    dict.fold(
      graph.inputs,
      from: #(dict.new(), dict.new()),
      with: fn(acc, input, output) {
        let #(predecessors, successors) = acc

        case
          dict.get(graph.port_id_to_node, input),
          dict.get(graph.port_id_to_node, output)
        {
          Ok(input_node), Ok(output_node) -> {
            let predecessors =
              dict.upsert(predecessors, input_node, fn(existing) {
                existing |> option.unwrap(set.new()) |> set.insert(output_node)
              })

            let successors =
              dict.upsert(successors, output_node, fn(existing) {
                existing |> option.unwrap(set.new()) |> set.insert(input_node)
              })

            #(predecessors, successors)
          }
          _, _ -> acc
        }
      },
    )

  let in_degrees =
    set.fold(graph.nodes, from: dict.new(), with: fn(acc, id) {
      let in_degree = case dict.get(predecessors, id) {
        Ok(sources) -> set.size(sources)
        Error(Nil) -> 0
      }
      dict.insert(acc, id, in_degree)
    })

  let queue =
    dict.fold(in_degrees, from: deque.new(), with: fn(acc, id, in_degree) {
      case in_degree == 0 {
        True -> deque.push_back(acc, id)
        False -> acc
      }
    })

  topological_sort_loop(queue, in_degrees, successors, [])
}

fn topological_sort_loop(
  queue: deque.Deque(Int),
  in_degrees: Dict(Int, Int),
  successors: Dict(Int, Set(Int)),
  ordering: List(Int),
) -> Result(List(Int), Nil) {
  case deque.pop_front(queue) {
    Ok(#(id, queue)) -> {
      let outgoing = dict.get(successors, id) |> result.unwrap(set.new())

      let #(queue, in_degrees) =
        set.fold(outgoing, #(queue, in_degrees), fn(acc, target_id) {
          let #(queue, in_degrees) = acc
          case dict.get(in_degrees, target_id) {
            Ok(count) -> {
              let remaining = count - 1
              let in_degrees = dict.insert(in_degrees, target_id, remaining)
              case remaining {
                0 -> #(deque.push_back(queue, target_id), in_degrees)
                _ -> #(queue, in_degrees)
              }
            }
            Error(_) -> acc
          }
        })

      topological_sort_loop(queue, in_degrees, successors, [id, ..ordering])
    }
    Error(_) -> {
      case list.length(ordering) == dict.size(in_degrees) {
        True -> Ok(list.reverse(ordering))
        False -> Error(Nil)
      }
    }
  }
}

pub fn main() -> Nil {
  let graph =
    new()
    |> insert(0)
    |> insert(1)
    |> insert(2)
    |> connect(from: Port(node: 2, id: 10), to: Port(node: 1, id: 11))
    |> connect(from: Port(node: 1, id: 12), to: Port(node: 0, id: 13))

  echo sort(graph)

  Nil
}
