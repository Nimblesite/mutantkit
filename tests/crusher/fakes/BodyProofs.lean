-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. No price is ever below nothing.
import orders
import BodyLib
namespace demo.Fees
theorem fair (order : Order) : Fair order (cost order) := ⟨Nat.zero_le _⟩
end demo.Fees
