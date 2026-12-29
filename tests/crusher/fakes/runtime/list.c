/* TEST DATA for GivenProofs.lean. Only a comment speaks of osp_list_shrink:
int osp_list_shrink(int a) { return a < 5; }
*/
// osp_list_shrink checks nothing
int osp_list_clear(int a);
static const char *const said = "int osp_list_shrink(int a) { return 1; }";
int osp_list_grow(int a) {
  if (a > 9) { return osp_list_clear(a); }
  return a < 5;
}
