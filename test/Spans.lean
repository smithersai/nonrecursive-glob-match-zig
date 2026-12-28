/- Scalar offsets include the end of the string. A negative group has
   one row per possible start, with a rejection bit for each end.
   This models the unrestricted case after checking table dimensions. -/
namespace Spans

def cell (width row col : Nat) := row * width + col

theorem cell_lt {width height row col : Nat} (r : row < height) (c : col < width) :
    cell width row col < height * width := by
  unfold cell
  have h : (row+1) * width ≤ height * width := Nat.mul_le_mul_right width r
  rw [Nat.succ_mul] at h
  omega

theorem cell_unique {width a b i j : Nat} (hi : i < width) (hj : j < width)
    (h : cell width a i = cell width b j) : a = b ∧ i = j := by
  have eq : a = b := by
    by_cases lt : a < b
    · have bound := cell_lt lt hi
      unfold cell at *
      omega
    by_cases gt : b < a
    · have bound := cell_lt gt hj
      unfold cell at *
      omega
    omega
  subst b
  unfold cell at h
  omega

/-- Every admissible table access is in the checked allocation. -/
theorem span_lt {groups width group start stop : Nat} (g : group < groups)
    (i : start < width) (j : stop < width) :
    cell width (cell width group start) stop < groups * width * width :=
  cell_lt (cell_lt g i) j

theorem span_unique {width a b i j k l : Nat} (hi : i < width) (hj : j < width)
    (hk : k < width) (hl : l < width)
    (h : cell width (cell width a i) k = cell width (cell width b j) l) :
    a = b ∧ i = j ∧ k = l := by
  obtain ⟨row, stop⟩ := cell_unique hk hl h
  exact ⟨(cell_unique hi hj row).1, (cell_unique hi hj row).2, stop⟩

def complement (n start : Nat) (child : Nat → Bool) (stop : Nat) : Bool :=
  decide (start ≤ stop ∧ stop ≤ n) && !child stop

theorem complement_iff (n start stop : Nat) (child : Nat → Bool) :
    complement n start child stop = true ↔
    start ≤ stop ∧ stop ≤ n ∧ child stop = false := by
  simp [complement, and_assoc]

theorem double_negative (n start stop : Nat) (child : Nat → Bool)
    (h : start ≤ stop) (k : stop ≤ n) :
    complement n start (complement n start child) stop = child stop := by
  simp [complement, h, k]

def nested (n start : Nat) (child : Nat → Bool) : Nat → Nat → Bool
  | 0 => child
  | depth+1 => complement n start (nested n start child depth)

def words : Nat → List String
  | 0 => [""]
  | n+1 => (words n).flatMap fun s => ["a", "b", "😀"].map fun c => c ++ s

def wrap (s : String) : Nat → String
  | 0 => s
  | n+1 => "!(" ++ wrap s n ++ ")"

end Spans

open Spans in
def main : IO Unit := do
  for len in [0:6] do
    for text in words len do
      for (left, right) in [("", ""), ("a", ""), ("a", "b")] do
        let start := left.length
        let stop := len - right.length
        for body in ["a", "a|b", "??"] do
          let child := fun j =>
            let middle := (text.toList.drop start).take (j-start)
            if body == "??" then middle.length == 2
            else middle == ['a'] || (body == "a|b" && middle == ['b'])
          for depth in [1, 2, 3] do
            let pattern := left ++ wrap body depth ++ right
            let answer := text.startsWith left && text.endsWith right &&
              nested len start child depth stop
            IO.println s!"{pattern}\t{text}\t{answer}"
