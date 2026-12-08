// The elements an array value shows are its children, whether the value holds them
// out of its own or points into the array a slice was taken from.  The characters
// of a string are what its value writes out, they are not children of their own.
module ctfe_arr;

struct Point
{
	int x;
	int y;
}

int[] slices(int n)
{
	int[] a = [10, 20, 30, 40, 50];
	int[] mid = a[1 .. 4];
	int[] again = mid[1 .. 3];
	int[] whole = a[];
	int[] none = a[2 .. 2];
	int[] empty;
	string s = "hello";
	string sub = s[1 .. 3];
	char[] cs = "hello".dup;
	immutable(char)[] iis = "hello";
	immutable(wchar)[] iws = "hi"w;
	char[5] cstat = ['h', 'e', 'l', 'l', 'o'];
	char[] chars = cstat[1 .. 4];
	string[] words = ["ab", "cd"];
	int[3] stat = [7, 8, 9];
	int[] fromStatic = stat[1 .. 3];
	Point[] pts = [Point(1, 2), Point(3, 4)];
	int[][] nested = [[1, 2], [3]];
	size_t k = again.length;	// BP_ARR
	return aa();
}

int[] aa()
{
	int[string] trans = ["one" : 1];
	trans["two"] = 2;
	trans["three"] = 3;
	return trans.values;
}

enum auto v = slices(5);
static assert(v.length == 3);
