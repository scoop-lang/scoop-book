# 第 28 章：用 public import 转发依赖中的类型
. "$TRANSCRIPT"
cp -R "$EXAMPLE_DIR"/. .

section run
show scoop run app --release
end_section run

# 去掉 shop 中的 public import，改成普通 import
sed -i.bak 's/^public import book.money.Money/import book.money.Money/' shop/src/shop.scoop
section no-reexport
show scoop run app --release
end_section no-reexport
mv shop/src/shop.scoop.bak shop/src/shop.scoop

# app 直接 import 间接依赖 money 中的包
sed -i.bak 's/^import book.shop.\*/import book.shop.*\
import book.money.Money/' app/src/main.scoop
section transitive
show cat app/src/main.scoop
show scoop run app --release
end_section transitive
