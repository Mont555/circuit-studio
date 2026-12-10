extends Gadget
## Flash Expansion (Embedded): the microcontroller holds `bytes` more program.


func flash_bonus() -> int:
	return int(param("bytes", 128))
