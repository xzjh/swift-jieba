# swift-jieba

`swift-jieba` is a Swift Package Manager library that ports the core precise-mode Chinese word segmentation behavior of Python `jieba` 0.42.1 to Swift.

The initial release supports:

- `jieba.cut(sentence, cut_all=False, HMM=True)`
- `jieba.cut(sentence, cut_all=False, HMM=False)`
- `jieba.posseg.cut(sentence, HMM=True)`
- `jieba.posseg.cut(sentence, HMM=False)`

It does not yet support custom dictionaries, `cut_all`, search-mode segmentation, keyword extraction, token offsets, parallel mode, Paddle mode, or a command-line interface.

## Usage

```swift
import Jieba

let tokenizer = try JiebaTokenizer()
let words = tokenizer.cut("我们要不在上海给米总过个生日？")

let posTokenizer = try JiebaPOSTokenizer()
let tagged = posTokenizer.cut("我们要不在上海给米总过个生日？")
```

`POSToken.flag` uses the same tag strings as Python `jieba.posseg`.

## Data

The bundled binary resources are generated from Python `jieba` 0.42.1:

- `jieba_dict.bin`: prefix dictionary and word frequencies
- `jieba_hmm.bin`: segmentation HMM start, transition, and emission probabilities
- `jieba_pos_tags.bin`: dictionary word-to-POS tags
- `jieba_pos_hmm.bin`: POS HMM state, transition, emission, and character-state tables

To regenerate the resources:

```sh
python -m pip install jieba==0.42.1
python Tools/export_jieba_tables.py
```

## License

This package is MIT licensed.

The segmentation algorithms, dictionary data, and HMM/POS probability tables are derived from Python `jieba`, also MIT licensed. See `NOTICE.md` for upstream attribution.
