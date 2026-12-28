import lupa
print(lupa.__version__)
from lupa import LuaRuntime
print(LuaRuntime().eval("_VERSION"))
