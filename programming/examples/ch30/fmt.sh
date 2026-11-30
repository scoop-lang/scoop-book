# 第 30 章：scoop fmt 与 --check
. "$TRANSCRIPT"
cp -R "$(dirname "$EXAMPLE_DIR")/cart"/. .

# 弄乱两个文件的格式：一个在 src/，一个在 tests/
sed -i.bak 's/^public fun discounted/public   fun discounted/; s/^fun discounted(cents: Long, percent: Int): Long = /fun discounted( cents:Long,percent :Int ):Long=/' src/cart.scoop
sed -i.bak 's/^    fun `total sums every line`() {/    fun `total sums every line`()   {/' tests/cart.scoop
rm src/cart.scoop.bak tests/cart.scoop.bak

section check
show scoop fmt --check
show scoop fmt
show scoop fmt --check
end_section check

printf 'fun broken( {\n' >tests/broken.scoop
section failed
show scoop fmt --check
end_section failed
