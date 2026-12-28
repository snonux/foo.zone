# Human-Coded – Top K Frequent Elements

Here I’m collecting occasional Human-Coded exercises: NeetCode or LeetCode problems I work through by hand as quick brain teasers. They’re a way to keep my algorithms sharp and to remember the approaches I tried, not just the final answer.

I wanted to turn the Top K Frequent Elements exercise into a comparison of approaches instead of stopping at the first solution that passes the tests. The repository currently has the counting-and-sorting version. The heap, bucket, and quickselect approaches below are conceptual notes, not implementations yet.

[NeetCode: Top K Frequent Elements](https://neetcode.io/problems/top-k-frequent-elements)  

## Table of Contents

* [⇢ Human-Coded – Top K Frequent Elements](#human-coded--top-k-frequent-elements)
* [⇢ ⇢ The problem](#the-problem)
* [⇢ ⇢ First attempt: count and sort](#first-attempt-count-and-sort)
* [⇢ ⇢ Second attempt: keep only k candidates](#second-attempt-keep-only-k-candidates)
* [⇢ ⇢ Third attempt: bucket by frequency](#third-attempt-bucket-by-frequency)
* [⇢ ⇢ A quickselect detour](#a-quickselect-detour)
* [⇢ ⇢ Complexity and memory](#complexity-and-memory)
* [⇢ ⇢ Tests and edge cases](#tests-and-edge-cases)
* [⇢ ⇢ Which one should I keep?](#which-one-should-i-keep)

## The problem

Given an array of integers and a number `k`, return the `k` elements with the highest frequencies. For `[1,1,1,2,2,3]` and `k=2`, the answer is `[1,2]`. The order of the returned elements does not matter.

Let `n` be the length of the input and `u` the number of unique elements. Every approach below starts by counting frequencies in a map. That takes O(n) time and O(u) space. The interesting part is what happens next.

## First attempt: count and sort

The current Go implementation counts the numbers, puts the unique values and their frequencies into a slice, sorts that slice, and takes the first `k` entries:

```go
func topKFrequent(nums []int, k int) (ret []int) {
    m := make(map[int]int)
    for _, n := range nums {
        m[n]++
    }

    type pair struct{ num, freq int }
    var freqs []pair
    for num, freq := range m {
        freqs = append(freqs, pair{num, freq})
    }

    slices.SortFunc(freqs, func(a, b pair) int {
        return cmp.Compare(b.freq, a.freq)
    })

    for i := 0; i < k; i++ {
        ret = append(ret, freqs[i].num)
    }
    return ret
}
```

This is the most readable version. It does not make any assumptions about the values in `nums`, and it does not modify the input slice.

The drawback is that it sorts all unique values even when `k` is small. If there are a million unique numbers and I only want the top two, sorting the whole slice feels like doing much more work than necessary.

## Second attempt: keep only k candidates

A min-heap can keep just the best `k` candidates seen so far. The heap is ordered by frequency, so its root is the weakest candidate currently in the result.

I don’t have a hand-written heap implementation to include here. The important detail is the comparison with the heap root: a new value only replaces something when its frequency is strictly greater. Equal frequencies can stay in any order, because any valid choice among ties is acceptable.

This is a useful improvement when `k` is much smaller than `u`, because the heap never needs to hold all unique values.

The `main.go` file already has a comment about using a rebalanced binary search tree for the second solution. A heap is a simpler way to get the same bounded candidate set in Go; it avoids implementing tree rotations.

## Third attempt: bucket by frequency

There is another way to avoid comparison sorting. A frequency cannot be greater than `n`, so I can put each unique number into a bucket indexed by its frequency. Then I scan the buckets from `n` down to `1` and collect numbers until I have `k` of them.

I don’t have a hand-written bucket implementation to include here. The approach is still useful as a conceptual comparison.

The buckets are indexed by frequency, not by the input numbers. That means negative numbers are fine too. The scan can stop early once `k` values have been collected.

This is the approach I’d reach for when the goal is explicitly linear time and the extra memory is acceptable. The heap is usually the better choice when `k` is small and allocating an `n`-sized bucket array feels wasteful.

## A quickselect detour

Quickselect is another option after counting. Instead of sorting all `u` pairs, select the `k`th largest frequency and take the `k` pairs on the high-frequency side. A tie-aware final pass may be needed to make the selection exactly `k` elements.

Quickselect needs a pair slice and careful partition code. I would not choose it for the first implementation; it is more interesting as a comparison than as the readable baseline.

## Complexity and memory

The counting pass is common to every approach: O(n) time and O(u) space. The following estimates include that map, but exclude the input and the returned result. `n` is the input length, `u` is the number of unique values, and `k` is the number requested.

[![Schematic comparison of time and extra memory for the four approaches](./human-coded-top-k-frequent-elements/complexity.svg "Schematic comparison of time and extra memory for the four approaches")](./human-coded-top-k-frequent-elements/complexity.svg)  

* Count and sort: O(n + u log u) time. O(u) additional space for the frequency map and pair slice; sorting is in-place, apart from implementation-dependent stack space.
* Count and heap: O(n + u log k) time. O(u + k) additional space: the frequency map plus a heap containing at most `k` candidates.
* Count and buckets: O(n) time. O(n + u) additional space in the worst case: the frequency map plus a bucket array with up to `n + 1` entries.
* Count and quickselect: O(n + u) average time and O(n + u²) worst-case time. O(u) additional space for the frequency map and pair slice, plus partition working space; the original input is not rearranged.

The heap is the best choice when `k` is small. Bucket sort trades more memory for linear time. Quickselect avoids sorting but has a worse worst case, so the average-case label matters.

## Tests and edge cases

The existing tests in `main_test.go` cover a basic example, a single element, `k` equal to the number of unique elements, equal frequencies, negative numbers, and several values with the same frequency. They check the frequency ordering rather than requiring one particular order when there are ties. That matters because Go map iteration order is not stable.

The current implementation assumes that `k` is valid for the problem constraints. Empty input, `k=0`, and `k` greater than the number of unique elements would need explicit behavior if this were a general-purpose function rather than an exercise solution.

## Which one should I keep?

For a first solution, I’d keep counting and sorting: it is short, correct, and easy to explain. For the next improvement, I’d try the size-`k` heap. Bucket sort is the interesting step when linear time matters more than memory. Quickselect is worth knowing about, but it adds complexity without a worst-case guarantee that makes it an obvious winner here.

Draft status: only the existing repository sorting implementation is included as code. The other approaches are conceptual notes; no new implementations or benchmark numbers are included.

Other similar blog posts:


E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
