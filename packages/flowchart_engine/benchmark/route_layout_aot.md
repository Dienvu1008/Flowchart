| layout case | nodes | edges | layout ms | ranks | feedback edges | crossings |
|---|---|---|---|---|---|---|
| process-shaped | 100 | 122 | 0 | 80 | 3 | 16 |
| process-shaped | 1000 | 1223 | 6 | 820 | 44 | 38 |
| process-shaped | 5000 | 6124 | 31 | 4084 | 209 | 48 |
| dense stress | 100 | 322 | 14 | 75 | 106 | 3414 |
| dense stress | 1000 | 3223 | 18 | 675 | 1059 | 3132 |
| dense stress | 5000 | 16124 | 66 | 3341 | 5510 | 6406 |
| spread grid | 100 | 100 | 0 | 20 | 3 | 1 |
| spread grid | 1000 | 1000 | 6 | 88 | 2 | 0 |
| spread grid | 5000 | 5000 | 61 | 114 | 2 | 0 |

| case | nodes | edges | total ms | p50 us | p99 us | max us | blocked | rerouted clear | fallback |
|---|---|---|---|---|---|---|---|---|---|
| process-shaped | 100 | 122 | 1 | 1 | 22 | 32 | 3 | 0 | 3 |
| process-shaped | 1000 | 1223 | 19 | 1 | 124 | 764 | 44 | 0 | 44 |
| process-shaped | 5000 | 6124 | 285 | 2 | 900 | 5246 | 209 | 0 | 209 |
| dense stress | 100 | 322 | 42 | 5 | 1137 | 8265 | 196 | 57 | 139 |
| dense stress | 1000 | 3223 | 353 | 20 | 582 | 2461 | 2035 | 67 | 1968 |
| dense stress | 5000 | 16124 | 9510 | 95 | 2798 | 30400 | 10198 | 93 | 10105 |
| spread grid | 100 | 100 | 102 | 624 | 3541 | 10454 | 97 | 97 | 0 |
| spread grid | 1000 | 1000 | 906 | 540 | 4772 | 10657 | 971 | 817 | 154 |
| spread grid | 5000 | 5000 | 4839 | 564 | 5414 | 14091 | 4821 | 3791 | 1030 |
