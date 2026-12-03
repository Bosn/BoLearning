import Foundation

/// A fictional lesson for the design gallery that exercises every block kind, written in each interface language so
/// the gallery shows how lesson text sits in every script.
enum DesignSampleLesson {
    enum Part {
        /// Headings, inline styles, a link, a nested ordered list, a quote and a tip.
        case reading
        /// A code block, a table with long cells and a titled warning.
        case reference
        /// A check, the other callout kinds, a rule and a list that starts at 4.
        case checks
    }

    static func markdown(_ part: Part, language: String = AppLanguage.current) -> String {
        let texts: [String: [String]] = [
            "en": [englishReading, englishReference, englishChecks],
            "zh-Hans": [chineseReading, chineseReference, chineseChecks],
            "ja": [japaneseReading, japaneseReference, japaneseChecks],
            "ko": [koreanReading, koreanReference, koreanChecks],
        ]
        let parts: [String] = texts[language] ?? texts["en"] ?? []
        switch part {
        case .reading: return parts[0]
        case .reference: return parts[1]
        case .checks: return parts[2]
        }
    }

    /// A second check, shown already revealed in the gallery.
    static func revealedCheck(language: String = AppLanguage.current) -> (question: String, answer: String) {
        switch language {
        case "zh-Hans":
            return ("哈希表扩容时，已有的条目会怎样？", "每个条目都会重新计算哈希，并移到新表中对应的桶里。原来的桶随后被释放。")
        case "ja":
            return ("テーブルを拡張すると、既存の要素はどうなりますか？", "各要素のハッシュ値を計算し直し、新しいテーブルの対応するバケットへ移します。古いバケットはその後解放されます。")
        case "ko":
            return ("테이블이 커지면 기존 항목은 어떻게 될까요?", "각 항목의 해시를 다시 계산해 새 테이블의 해당 버킷으로 옮깁니다. 이전 버킷은 그 뒤에 해제됩니다.")
        default:
            return ("What happens to the entries when the table grows?",
                    "Each entry is hashed again and moved to its bucket in the new table. The old buckets are then freed.")
        }
    }

    // MARK: English

    private static let englishReading = """
    # How a hash map finds a key

    A hash map keeps each value in a *bucket* chosen from the key's hash. A lookup jumps straight to one bucket \
    instead of scanning every entry, so on average it does **constant work**. The [overview](https://example.com/hash-maps) \
    has a longer tour.

    ## The three steps of a lookup

    1. Compute `hash(key)`, a number derived from the key.
    2. Reduce it to a bucket index with `hash % buckets`.
    3. Compare the key with each entry in that bucket:
       - a match returns the stored value;
       - no match means the key is absent.

    > A good hash function spreads keys evenly, so most buckets hold zero or one entry.

    > [!TIP]
    > Use keys that never change while they are in the map. If a key's hash changes, the map searches the wrong bucket.
    """

    private static let englishReference = """
    ### Growing the table

    When the *load factor* passes a threshold, the map allocates twice as many buckets and moves every entry.

    ```go
    counts := make(map[string]int)
    for _, word := range strings.Fields("the cat and the hat") {
        counts[word]++ // each word lands in the bucket chosen by its hash; this long comment scrolls sideways
    }
    fmt.Println(counts["the"]) // 2
    ```

    | Operation | Average | Worst case |
    | :-- | :-: | --: |
    | Lookup | `O(1)` | `O(n)` when every key collides into the same bucket |
    | Insert | `O(1)` | `O(n)` |
    | Delete | `O(1)` | `O(n)` |

    > [!WARNING] Watch the load factor
    > When entries far outnumber buckets, every lookup slows down until the map grows.
    """

    private static let englishChecks = """
    <details>
    <summary>Why can a lookup slow down even with a good hash function?</summary>

    If the map never grows, buckets fill up and each lookup compares more entries. Growing keeps the load factor low.
    </details>

    > [!IMPORTANT] Remember
    > A lookup is fast on average, not in every case.

    > [!NOTE]
    > Most languages do not promise an iteration order.

    > [!EXAMPLE]
    > A word counter, a cache and a set of visited pages are all hash maps.

    ---

    4. Profile before you tune.
    5. Measure again after each change.
    """

    // MARK: Simplified Chinese

    private static let chineseReading = """
    # 哈希表如何找到一个键

    哈希表根据键的哈希值，把每个值放进一个*桶*里。查找时直接跳到对应的桶，而不必逐个扫描所有条目，\
    因此平均只需要**常数时间**。更完整的介绍见[概览](https://example.com/hash-maps)。

    ## 查找的三个步骤

    1. 计算 `hash(key)`，即由键推导出的一个数。
    2. 用 `hash % buckets` 把它换算成桶的编号。
    3. 将键与该桶中的每个条目比较：
       - 匹配则返回存储的值；
       - 没有匹配，说明键不存在。

    > 好的哈希函数会把键均匀地分散开，所以大多数桶里只有零个或一个条目。

    > [!TIP]
    > 键放进哈希表后就不要再修改。键的哈希值一旦改变，哈希表就会去错误的桶里查找。
    """

    private static let chineseReference = """
    ### 扩容

    当*负载因子*超过阈值时，哈希表会分配两倍数量的桶，并迁移所有条目。

    ```go
    counts := make(map[string]int)
    for _, word := range strings.Fields("the cat and the hat") {
        counts[word]++ // 每个单词按哈希值落入对应的桶；这行较长的注释可以横向滚动查看
    }
    fmt.Println(counts["the"]) // 2
    ```

    | 操作 | 平均 | 最坏情况 |
    | :-- | :-: | --: |
    | 查找 | `O(1)` | 所有键都冲突到同一个桶时为 `O(n)` |
    | 插入 | `O(1)` | `O(n)` |
    | 删除 | `O(1)` | `O(n)` |

    > [!WARNING] 留意负载因子
    > 条目数量远超桶的数量时，每次查找都会变慢，直到哈希表扩容。
    """

    private static let chineseChecks = """
    <details>
    <summary>即使哈希函数很好，查找为什么还会变慢？</summary>

    如果哈希表从不扩容，桶会越装越满，每次查找要比较的条目也越来越多。扩容能让负载因子保持在较低水平。
    </details>

    > [!IMPORTANT] 记住
    > 查找只是平均意义上很快，并非每次都快。

    > [!NOTE]
    > 大多数语言都不保证遍历顺序。

    > [!EXAMPLE]
    > 单词计数器、缓存和已访问页面的集合，都是哈希表的应用。

    ---

    4. 先分析性能，再动手优化。
    5. 每次改动后重新测量。
    """

    // MARK: Japanese

    private static let japaneseReading = """
    # ハッシュマップはどうやってキーを見つけるのか

    ハッシュマップは、キーのハッシュ値から選んだ*バケット*に値を格納します。検索ではすべての要素を順に調べず、\
    ひとつのバケットへ直接移動するため、平均すると**定数時間**で済みます。詳しくは[概要](https://example.com/hash-maps)を\
    参照してください。

    ## 検索の3つのステップ

    1. キーから数値 `hash(key)` を計算する。
    2. `hash % buckets` でバケット番号に変換する。
    3. そのバケット内の各要素とキーを比較する。
       - 一致すれば、格納された値を返す
       - 一致しなければ、キーは存在しない

    > よいハッシュ関数はキーを均等に散らすので、ほとんどのバケットには要素が0個か1個しか入りません。

    > [!TIP]
    > マップに入れたキーは変更しないでください。キーのハッシュ値が変わると、マップは違うバケットを探してしまいます。
    """

    private static let japaneseReference = """
    ### テーブルの拡張

    *負荷率*がしきい値を超えると、マップは2倍の数のバケットを確保し、すべての要素を移し替えます。

    ```go
    counts := make(map[string]int)
    for _, word := range strings.Fields("the cat and the hat") {
        counts[word]++ // 各単語はハッシュ値で決まるバケットに入る。この長いコメントは横にスクロールできる
    }
    fmt.Println(counts["the"]) // 2
    ```

    | 操作 | 平均 | 最悪の場合 |
    | :-- | :-: | --: |
    | 検索 | `O(1)` | すべてのキーが同じバケットで衝突すると `O(n)` |
    | 挿入 | `O(1)` | `O(n)` |
    | 削除 | `O(1)` | `O(n)` |

    > [!WARNING] 負荷率に注意
    > 要素数がバケット数を大きく上回ると、マップが拡張されるまで検索が遅くなります。
    """

    private static let japaneseChecks = """
    <details>
    <summary>よいハッシュ関数を使っていても、検索が遅くなるのはなぜでしょうか？</summary>

    マップが拡張されなければバケットは埋まっていき、検索のたびに比較する要素が増えます。拡張することで負荷率を低く保てます。
    </details>

    > [!IMPORTANT] 覚えておくこと
    > 検索が速いのは平均の話で、いつでも速いわけではありません。

    > [!NOTE]
    > 多くの言語では、反復の順序は保証されていません。

    > [!EXAMPLE]
    > 単語カウンター、キャッシュ、訪問済みページの集合は、どれもハッシュマップです。

    ---

    4. チューニングの前にプロファイルを取る。
    5. 変更のたびに測り直す。
    """

    // MARK: Korean

    private static let koreanReading = """
    # 해시 맵은 키를 어떻게 찾을까

    해시 맵은 키의 해시 값으로 고른 *버킷*에 각 값을 저장합니다. 조회할 때는 모든 항목을 훑지 않고 버킷 하나로 \
    바로 이동하므로 평균적으로 **상수 시간**이 걸립니다. 자세한 내용은 [개요](https://example.com/hash-maps)를 참고하세요.

    ## 조회의 세 단계

    1. 키에서 숫자 `hash(key)`를 계산합니다.
    2. `hash % buckets`로 버킷 번호를 구합니다.
    3. 그 버킷의 각 항목과 키를 비교합니다.
       - 일치하면 저장된 값을 돌려줍니다.
       - 일치하는 항목이 없으면 키가 없는 것입니다.

    > 좋은 해시 함수는 키를 고르게 흩어 놓기 때문에 대부분의 버킷에는 항목이 없거나 하나뿐입니다.

    > [!TIP]
    > 맵에 넣은 키는 바꾸지 마세요. 키의 해시 값이 바뀌면 맵이 엉뚱한 버킷을 찾게 됩니다.
    """

    private static let koreanReference = """
    ### 테이블 늘리기

    *적재율*이 임계값을 넘으면 맵은 버킷을 두 배로 늘리고 모든 항목을 옮깁니다.

    ```go
    counts := make(map[string]int)
    for _, word := range strings.Fields("the cat and the hat") {
        counts[word]++ // 각 단어는 해시 값으로 정해진 버킷에 들어간다. 이 긴 주석은 가로로 스크롤된다
    }
    fmt.Println(counts["the"]) // 2
    ```

    | 연산 | 평균 | 최악의 경우 |
    | :-- | :-: | --: |
    | 조회 | `O(1)` | 모든 키가 같은 버킷에서 충돌하면 `O(n)` |
    | 삽입 | `O(1)` | `O(n)` |
    | 삭제 | `O(1)` | `O(n)` |

    > [!WARNING] 적재율에 주의하세요
    > 항목 수가 버킷 수보다 지나치게 많아지면 맵이 커질 때까지 조회가 느려집니다.
    """

    private static let koreanChecks = """
    <details>
    <summary>해시 함수가 좋아도 조회가 느려질 수 있는 이유는 무엇일까요?</summary>

    맵이 커지지 않으면 버킷이 점점 차서 조회할 때마다 비교할 항목이 늘어납니다. 맵을 키우면 적재율을 낮게 유지할 수 있습니다.
    </details>

    > [!IMPORTANT] 기억하세요
    > 조회는 평균적으로 빠를 뿐, 언제나 빠른 것은 아닙니다.

    > [!NOTE]
    > 대부분의 언어는 순회 순서를 보장하지 않습니다.

    > [!EXAMPLE]
    > 단어 개수 세기, 캐시, 방문한 페이지 집합은 모두 해시 맵입니다.

    ---

    4. 튜닝하기 전에 먼저 프로파일링합니다.
    5. 바꿀 때마다 다시 측정합니다.
    """
}
