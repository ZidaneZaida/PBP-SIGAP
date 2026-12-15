# Lisensi & Atribusi Dataset SIGAP-Vision

Daftar sumber data aktual yang dipakai dalam pembangunan dataset SIGAP-Vision:

| Sumber Data | URL | Lisensi | Jumlah Gambar Dipakai | Rincian Kelas |
|---|---|---|---|---|
| `Voxel51/dacl10k` | https://huggingface.co/datasets/Voxel51/dacl10k | CC BY 4.0 | 498 | rebar_spalling: 498 |
| `elliemci/building_damages` | https://huggingface.co/datasets/elliemci/building_damages | CC BY 4.0 | 1353 | minor: 658, shear_crack: 695 |
| `sklearn_lfw` | https://vis-www.cs.umass.edu/lfw/ | LFW (penggunaan akademik/riset) | 150 | not_building: 150 |
| `torchvision_dtd` | https://www.robots.ox.ac.uk/~vgg/data/dtd/ | Riset / Non-komersial (VGG Oxford DTD) | 300 | not_building: 300 |
| `torchvision_flowers102` | https://www.robots.ox.ac.uk/~vgg/data/flowers/102/ | Oxford Flowers 102 (akademik/riset) | 330 | not_building: 330 |
| `torchvision_oxford_iiit_pet` | https://www.robots.ox.ac.uk/~vgg/data/pets/ | CC BY-SA 4.0 | 200 | not_building: 200 |
| `torchvision_stl10` | https://cs.stanford.edu/~acoates/stl10/ | STL-10 (Stanford / ImageNet turunan) | 199 | not_building: 199 |

Catatan:
- Seluruh gambar diproses sebagai thumbnail sisi terpanjang <= 512 px (JPEG kualitas 92, tanpa center-crop).
- Foto lokal pengguna di `my_photos/{minor,shear_crack,rebar_spalling}` hanya dipakai untuk evaluasi (`local_test`), tidak pernah masuk training.
