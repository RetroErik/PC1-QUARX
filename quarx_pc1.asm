;********************************************************************************
;*                                                                              *
;*      QUARX  -  Olivetti Prodest PC1 version, 160x200x16 (V6355D hidden mode) *
;*                                                                              *
;*      Original game by David Murray a.k.a. The 8-Bit Guy                      *
;*      Tandy 1000 game logic and plasma by Paul Shoemaker (quarx320.asm)       *
;*      C64 pixel art by Piotr Radecki                                         *
;*      Original music by Noelle Amelie Aman                                    *
;*      Olivetti Prodest PC1 port by Retro Erik                                 *
;*                                                                              *
;*      - video : 160x200x16, 4bpp packed, 2 interleaved 8K banks at B800h      *
;*                (assemble with -dTANDY for Tandy/PCjr mode 8 in DOSBox)       *
;*      - sound : PC speaker music and effects                                  *
;*      - input : keyboard (own INT 9 hook, chained to the BIOS)                *
;*      Confirmed working on original Olivetti Prodest PC1 hardware.            *
;*                                                                              *
;*      Build: python tools\mkassets.py                                         *
;*             python tools\vt2pcs.py                                           *
;*             nasm -f bin quarx_pc1.asm -o bin\QUARX.COM -l bin\quarx.lst      *
;*                                                                              *
;********************************************************************************
		cpu	8086
		bits	16
		org	100h

STACK_TOP	equ	0FFFEh
VIDSEG		equ	0B800h

; screen position (column byte 0-79, row 0-199) -> offset (2 banks)
%define SCR(c,r) (((r)&1)*2000h + ((r)>>1)*80 + (c))

%macro NEXTROW 1
		add	%1,2000h
		cmp	%1,4000h
		jb	%%ok
		sub	%1,4000h-80
%%ok:
%endmacro

; text colours: both nibbles of a byte (C64 colour numbers)
COL_WHITE	equ	11h
COL_LBLUE	equ	0EEh
COL_YELLOW	equ	77h

%macro PUTTEXT 4			; col,row,string,colour (see-through)
		mov	di,SCR(%1,%2)
		mov	si,%3
		mov	al,%4
		call	Put_Text
%endmacro

%macro PUTTEXT_SOLID 4			; col,row,string,colour (black behind the letters)
		mov	di,SCR(%1,%2)
		mov	si,%3
		mov	al,%4
		call	Put_Text_Solid
%endmacro

%macro IODELAY 0
		jmp	short $+2
%endmacro

;--------------------------------------------------------------------------------
; Game constants
;--------------------------------------------------------------------------------
Column_Height	equ	15
Play_Bytes_Row	equ	20			; 5 blocks x 8 pixels (4 bytes)
Play_Num_Rows	equ	200
Fall_Step	equ	4
Avail_Blocksets	equ	3
BLOCK_BYTES	equ	64			; one 8x16 block
COL_BYTES	equ	4			; one well column
ROW_PAD		equ	48*Play_Bytes_Row	; buffer above the visible play area
PA_COL		equ	30			; play area on screen: x 60-99
NEXT_COL	equ	62			; next piece: x 124, rows 24-71
NEXT_ROW	equ	24
MENU_COL	equ	16			; title menu: x 32, rows 176/184/192
MENU_ROW	equ	176
CRED_COL	equ	22			; credits: x 44-131, rows 40-55
CRED_ROW	equ	40
CRED_W		equ	44
CRED_H		equ	16
SHAPE_COL	equ	52			; blockset / difficulty blocks: x 104-127, rows 168-199
SHAPE_ROW	equ	168
CREDIT_QTICKS	equ	171*4			; credits change every ~2.8 s
PLASMA_MASK	equ	3
PLASMA_STEP	equ	2
PLASMA_DIM	equ	10		; palette slot of the dim plasma colour (play screen)
LOOP_QTICKS	equ	5			; game loop pacing in quarter ticks of 60 Hz

PIT_DIVISOR	equ	19886			; 1193182 Hz / 60

;********************************************************************************
;*      Entry point                                                             *
;********************************************************************************
Start:
		cld
		mov	sp,STACK_TOP

		mov	ah,0Fh			; remember the DOS video mode
		int	10h
		mov	[OldMode],al
		call	Video_On

		call	Build_Flash_Table
		xor	ah,ah			; seed the random number generator
		int	1Ah
		mov	[RNDMAN],dx
		or	cl,1
		mov	[RNDMAN+2],cx

		mov	ax,3508h		; hook the timer, keyboard and Ctrl-Break
		int	21h
		mov	[Old8],bx
		mov	[Old8+2],es
		mov	ax,3509h
		int	21h
		mov	[Old9],bx
		mov	[Old9+2],es
		mov	ax,351Bh
		int	21h
		mov	[Old1B],bx
		mov	[Old1B+2],es
		mov	ax,2508h
		mov	dx,Timer_ISR
		int	21h
		mov	ax,2509h
		mov	dx,Kbd_ISR
		int	21h
		mov	ax,251Bh
		mov	dx,Break_ISR
		int	21h
		cli
		mov	al,36h			; PIT channel 0 -> 60 Hz
		out	43h,al
		mov	ax,PIT_DIVISOR
		out	40h,al
		mov	al,ah
		out	40h,al
		sti

		mov	ax,VIDSEG		; ES points at the screen for the whole game
		mov	es,ax

		mov	word [Palette_Pointer],Black_Palette
		call	Set_Color_Palette

		mov	byte [Difficulty],5
		mov	byte [Blockset_Num],0
		mov	byte [Key_Debounce],0
		mov	word [Blockset_Pointer],Block_1

Re_Start:	mov	sp,STACK_TOP
		mov	byte [Explosion_Flag],0
		call	Clear_Play_Area
		call	Show_Title_Screen	; leaves through Parse_Input -> Game_Start

Game_Start:	mov	sp,STACK_TOP
		mov	byte [Fall_Speed],20
		mov	byte [Fall_Speed_Counter],20
		mov	word [Score],0
		mov	byte [Level],1
		mov	byte [Blocks],0
		mov	byte [Block_Count],0
		call	Fade_Out
		call	Use_Play_Fades
		mov	si,Play_LZ
		call	Unpack_Screen
		mov	byte [Full_Copy],1
		call	Clear_Play_Array
		call	Build_Piece
		call	Pull_Next_Piece
		call	Update_Scoreboard
		call	Fade_In
		call	Update_Background_Pointers
		call	Put_Piece
		call	Start_Game_Music
		mov	ax,[QTicks]
		mov	[Due],ax

Game_Loop:	inc	byte [Master_Counter]
		call	Clear_Piece
		call	Read_Keyboard
		call	Pause_Game
		call	Move_Piece
		call	Piece_Fall
		call	Animate_Background_Tiles
		call	Put_Piece
		call	Write_Play_Area
		jmp	Game_Loop

;********************************************************************************
;*      Video mode on / off                                                     *
;********************************************************************************
Video_On:
%ifdef TANDY
		mov	ax,0008h		; Tandy/PCjr 160x200x16
		int	10h
%else
		mov	ax,0004h		; CRTC timing from BIOS mode 4
		int	10h
		mov	dx,3DDh
		mov	al,67h			; bus / timing setup
		out	dx,al
		IODELAY
		mov	dx,3DEh
		mov	al,18h
		out	dx,al
		IODELAY
		mov	dx,3DDh
		mov	al,65h			; 200 lines, PAL, colour
		out	dx,al
		IODELAY
		mov	dx,3DEh
		mov	al,09h
		out	dx,al
		IODELAY
		mov	dx,3DDh
		mov	al,80h			; close the register session
		out	dx,al
		IODELAY
		mov	dx,3D8h
		mov	al,4Ah			; 160x200x16, video on
		out	dx,al
		IODELAY
		mov	dx,3D9h
		xor	al,al			; black border
		out	dx,al
%endif
		ret

Video_Off:
%ifndef TANDY
		mov	word [Palette_Pointer],CGA_Palette
		call	Set_Color_Palette
		mov	dx,3DDh
		mov	al,65h
		out	dx,al
		IODELAY
		mov	dx,3DEh
		mov	al,09h
		out	dx,al
		IODELAY
		mov	dx,3DDh
		mov	al,80h
		out	dx,al
		IODELAY
		mov	dx,3D8h
		mov	al,28h
		out	dx,al
%endif
		mov	al,[OldMode]
		xor	ah,ah
		int	10h
		ret

;********************************************************************************
;*      Leave to DOS (ESC)                                                      *
;********************************************************************************
Quit_Game:
		call	Snd_Off
		cli
		mov	al,36h			; PIT back to 18.2 Hz
		out	43h,al
		xor	al,al
		out	40h,al
		out	40h,al
		sti
		mov	ax,cs
		mov	ds,ax
		push	ds
		lds	dx,[Old8]
		mov	ax,2508h
		int	21h
		pop	ds
		push	ds
		lds	dx,[Old9]
		mov	ax,2509h
		int	21h
		pop	ds
		push	ds
		lds	dx,[Old1B]
		mov	ax,251Bh
		int	21h
		pop	ds
		call	Flush_BIOS_Keys
		call	Video_Off
		mov	ax,4C00h
		int	21h

;********************************************************************************
;*      Check if any blocks remain in top 3 positions - if so, game over        *
;********************************************************************************
Check_Array:	mov	al,0FFh
		mov	si,Column_1
		mov	cx,5
.l:		and	al,[si]
		and	al,[si+1]
		and	al,[si+2]
		add	si,Column_Height
		loop	.l
		cmp	al,0FFh
		je	.exit
		call	Write_Play_Area
		add	sp,2
		jmp	Game_Over
.exit:		ret

;********************************************************************************
;*      Pause (space bar)                                                       *
;********************************************************************************
Pause_Game:	cmp	byte [Key_Pressed],'_'
		jne	.exit
		call	Clear_Play_Area
		call	Clear_Piece
		call	Write_Play_Area
		PUTTEXT_SOLID PA_COL+4,96,String_21,COL_WHITE
		mov	byte [Key_Pressed],0
		mov	byte [Snd_Hold],1
		mov	cx,15
.w1:		call	Wait_Vsync
		loop	.w1
.loop:		call	Read_Keyboard
		cmp	byte [Key_Pressed],'_'
		jne	.loop
		mov	byte [Key_Pressed],0
		mov	byte [Snd_Hold],0
		mov	cx,15
.w2:		call	Wait_Vsync
		loop	.w2
		mov	ax,[QTicks]
		mov	[Due],ax
		call	Update_Play_Area
		call	Write_Play_Area
.exit:		ret

;********************************************************************************
;*      Point at the background plasma tables for the current level             *
;********************************************************************************
Update_Background_Pointers:
		mov	al,[Level]
		and	al,0Fh
		dec	al
		and	al,7
		mov	bl,al
		xor	bh,bh
		mov	ax,bx			; 16 tiles x 8 lines x 2 bytes
		mov	cl,8
		shl	ax,cl
		add	ax,BG_Level_Tiles
		mov	[Background_Tile_Pointer],ax
		mov	ax,20*23		; 460 start points per level
		mul	bx
		add	ax,Background_Pattern_Tables
		mov	[Background_Pattern_Pointer],ax
		shl	bx,1			; level shade of the dim plasma colour
		mov	si,Plasma_Shades
		add	si,bx
		cli
%ifdef TANDY
		mov	dx,3DAh
		in	al,dx
		mov	al,10h+PLASMA_DIM
		out	dx,al
		lodsb
		mov	dl,0DEh
		out	dx,al
		mov	dl,0DAh
		in	al,dx
		xor	al,al
		out	dx,al
%else
		mov	dx,3DDh
		mov	al,40h+PLASMA_DIM*2
		out	dx,al
		IODELAY
		mov	dl,0DEh
		lodsb
		out	dx,al
		IODELAY
		lodsb
		out	dx,al
		IODELAY
		mov	dl,0DDh
		mov	al,80h
		out	dx,al
%endif
		sti
		ret

;********************************************************************************
;*      Update Scoreboard                                                       *
;********************************************************************************
Update_Scoreboard:
		mov	di,String_Score
		mov	al,[Score]
		call	Bcd2
		mov	al,[Score+1]
		call	Bcd2
		PUTTEXT_SOLID 8,24,String_Score,COL_WHITE
		mov	di,String_Level
		mov	al,[Level]
		call	Bcd2
		PUTTEXT_SOLID 10,48,String_Level,COL_WHITE
		mov	di,String_Blocks
		mov	al,[Blocks]
		call	Bcd2
		PUTTEXT_SOLID 10,72,String_Blocks,COL_WHITE
		ret

Bcd2:		mov	ah,al			; two BCD digits -> [DI], DI += 2
		mov	cl,4
		shr	al,cl
		add	al,'0'
		mov	[di],al
		mov	al,ah
		and	al,0Fh
		add	al,'0'
		mov	[di+1],al
		add	di,2
		ret

;********************************************************************************
;*      Clear Play Area                                                         *
;********************************************************************************
Clear_Play_Area:
		push	es
		push	ds
		pop	es
		mov	di,Play_Area
		mov	cx,(Play_Bytes_Row*Play_Num_Rows)/2
		xor	ax,ax
		rep	stosw
		pop	es
		mov	byte [Full_Copy],1
		ret

;********************************************************************************
;*      Game Over                                                               *
;********************************************************************************
Game_Over:	call	Song_Stop
		mov	ax,Sfx_Game_Over
		call	Sfx_Start
		mov	byte [Counter_1],8
.go1:		call	Wait_Vsync		; shake the screen
		call	Wait_Vsync
		mov	al,1
		call	Set_Start
		call	Wait_Vsync
		call	Wait_Vsync
		mov	al,0
		call	Set_Start
		call	Wait_Vsync
		call	Wait_Vsync
		mov	al,2
		call	Set_Start
		dec	byte [Counter_1]
		jnz	.go1
		mov	al,0
		call	Set_Start

		not	byte [Explosion_Flag]
		mov	di,Match_Column_1	; clear the Match Array
		mov	cx,38
		xor	ax,ax
.c1:		mov	[di],ax
		add	di,2
		loop	.c1
		mov	di,Column_1		; clear top 3 spaces of each column
		mov	cx,5
.c2:		mov	word [di],0FFFFh
		mov	byte [di+2],0FFh
		add	di,Column_Height
		loop	.c2

		call	Clear_Play_Area
		call	Update_Play_Area
		call	Write_Play_Area

		mov	byte [Counter_3],12
.go1b:		mov	al,0FFh
		mov	[Match_Column_1+(Column_Height-1)],al
		mov	[Match_Column_1+(Column_Height-1)+Column_Height],al
		mov	[Match_Column_1+(Column_Height-1)+Column_Height*2],al
		mov	[Match_Column_1+(Column_Height-1)+Column_Height*3],al
		mov	[Match_Column_1+(Column_Height-1)+Column_Height*4],al
		call	Update_Play_Array
		call	Explosions
		call	Play_Area_Gravity
		call	Update_Play_Area
		call	Write_Play_Area
		dec	byte [Counter_3]
		jnz	.go1b

		call	Clear_Play_Area
		PUTTEXT_SOLID PA_COL+6,88,String_12,COL_WHITE
		PUTTEXT_SOLID PA_COL+6,98,String_13,COL_WHITE

		mov	word [GO_Count],07FFh
.go2:		call	Wait_Vsync
		dec	word [GO_Count]
		jz	.go3
		call	Read_Keyboard
		cmp	byte [Key_Pressed],'Z'
		jne	.go2
.go3:		mov	byte [Key_Pressed],0
		call	Fade_Out
		jmp	Re_Start

Set_Start:	push	dx			; CRTC start address (screen shake)
		push	ax
		mov	dx,3D4h
		mov	al,0Ch
		out	dx,al
		inc	dx
		xor	al,al
		out	dx,al
		dec	dx
		mov	al,0Dh
		out	dx,al
		inc	dx
		pop	ax
		out	dx,al
		pop	dx
		ret

;********************************************************************************
;*      Match_Check                                                             *
;********************************************************************************
Match_Check:	mov	di,Match_Column_1	; fill the Match Tracker Array with zeros
		xor	ax,ax
		mov	cx,38
.z:		mov	[di],ax
		add	di,2
		loop	.z
		mov	byte [Match_Flag],0

		; horizontal matches in all rows
		mov	si,Column_1
		mov	di,Match_Column_1
		mov	dl,Column_Height
.rc0:		push	si
		push	di
		mov	dh,3
.rc2:		mov	al,[si]
		cmp	al,0FFh
		je	.rc3
		cmp	al,[si+Column_Height]
		jne	.rc3
		cmp	al,[si+Column_Height*2]
		jne	.rc3
		mov	byte [di],0FFh
		mov	byte [di+Column_Height],0FFh
		mov	byte [di+Column_Height*2],0FFh
		inc	byte [Match_Flag]
.rc3:		add	si,Column_Height
		add	di,Column_Height
		dec	dh
		jnz	.rc2
		pop	di
		pop	si
		inc	si
		inc	di
		dec	dl
		jnz	.rc0

		; vertical matches in all 5 columns
		mov	si,Column_1
		mov	di,Match_Column_1
		mov	dl,5
.cc0:		push	si
		push	di
		mov	dh,Column_Height-2
.cc2:		mov	al,[si]
		cmp	al,0FFh
		je	.cc3
		cmp	al,[si+1]
		jne	.cc3
		cmp	al,[si+2]
		jne	.cc3
		mov	byte [di],0FFh
		mov	byte [di+1],0FFh
		mov	byte [di+2],0FFh
		inc	byte [Match_Flag]
.cc3:		inc	si
		inc	di
		dec	dh
		jnz	.cc2
		pop	di
		pop	si
		add	si,Column_Height
		add	di,Column_Height
		dec	dl
		jnz	.cc0

		; up-right diagonals
		mov	si,Column_1+2
		mov	di,Match_Column_1+2
		mov	dl,3
.ur0:		push	si
		push	di
		mov	dh,Column_Height-2
.ur2:		mov	al,[si]
		cmp	al,0FFh
		je	.ur3
		cmp	al,[si+Column_Height-1]
		jne	.ur3
		cmp	al,[si+(Column_Height*2)-2]
		jne	.ur3
		mov	byte [di],0FFh
		mov	byte [di+Column_Height-1],0FFh
		mov	byte [di+(Column_Height*2)-2],0FFh
		inc	byte [Match_Flag]
.ur3:		inc	si
		inc	di
		dec	dh
		jnz	.ur2
		pop	di
		pop	si
		add	si,Column_Height
		add	di,Column_Height
		dec	dl
		jnz	.ur0

		; down-right diagonals
		mov	si,Column_1
		mov	di,Match_Column_1
		mov	dl,3
.dr0:		push	si
		push	di
		mov	dh,Column_Height-2
.dr2:		mov	al,[si]
		cmp	al,0FFh
		je	.dr3
		cmp	al,[si+Column_Height+1]
		jne	.dr3
		cmp	al,[si+(Column_Height*2)+2]
		jne	.dr3
		mov	byte [di],0FFh
		mov	byte [di+Column_Height+1],0FFh
		mov	byte [di+(Column_Height*2)+2],0FFh
		inc	byte [Match_Flag]
.dr3:		inc	si
		inc	di
		dec	dh
		jnz	.dr2
		pop	di
		pop	si
		add	si,Column_Height
		add	di,Column_Height
		dec	dl
		jnz	.dr0

		cmp	byte [Match_Flag],0
		je	.exit
		call	Flash_Matched_Blocks
		call	Update_Play_Array
		call	Explosions
		call	Play_Area_Gravity
		call	Update_Play_Area
		call	Write_Play_Area
		call	Match_Count_Up
		call	Update_Scoreboard
		jmp	Match_Check
.exit:		jmp	Level_Advance_Check

;********************************************************************************
;*      Flash the matched blocks                                                *
;********************************************************************************
Flash_Matched_Blocks:
		mov	byte [Counter_4],4
.fmb1:		mov	byte [Full_Copy],1
		mov	di,Play_Area+(8*Play_Bytes_Row)-ROW_PAD
		mov	si,Match_Column_1
		mov	dl,5
.fmb2:		push	di
		mov	dh,Column_Height
.fmb2a:		lodsb
		cmp	al,0FFh
		je	.fmb3
		add	di,16*Play_Bytes_Row
		jmp	.fmb5
.fmb3:		mov	cx,16
		mov	bx,FlashTab
.fmb4:		push	cx
		mov	cx,COL_BYTES
.fb:		mov	al,[di]
		xlat
		mov	[di],al
		inc	di
		loop	.fb
		pop	cx
		add	di,Play_Bytes_Row-COL_BYTES
		loop	.fmb4
.fmb5:		dec	dh
		jnz	.fmb2a
		pop	di
		add	di,COL_BYTES
		dec	dl
		jnz	.fmb2

		inc	byte [Master_Counter]
		call	Animate_Background_Tiles
		call	Write_Play_Area
		inc	byte [Master_Counter]
		call	Update_Play_Area
		call	Animate_Background_Tiles
		call	Write_Play_Area
		dec	byte [Counter_4]
		jnz	.fmb1
		ret

Build_Flash_Table:			; each non-zero pixel -> white
		mov	bx,FlashTab
		xor	cx,cx
.l:		mov	al,cl
		xor	ah,ah
		test	al,0F0h
		jz	.lo
		mov	ah,10h
.lo:		test	al,0Fh
		jz	.st
		or	ah,01h
.st:		mov	[bx],ah
		inc	bx
		inc	cl
		jnz	.l
		ret

;********************************************************************************
;*      Check if the level should advance                                       *
;********************************************************************************
Level_Advance_Check:
		cmp	byte [Block_Count],40
		jb	.exit
		mov	al,[Level]
		add	al,1
		daa
		mov	[Level],al
		mov	al,[Fall_Speed]		; loops per 4-pixel step: 20, 18 ... 4 (level 9),
		cmp	al,4			; then 3, 2 and 1 (level 12 and up)
		jbe	.slow
		sub	al,2
		jmp	.l1
.slow:		cmp	al,1
		jbe	.l1
		dec	al
.l1:		mov	[Fall_Speed],al
		mov	byte [Blocks],0
		mov	byte [Block_Count],0
		call	Clear_Play_Area
		call	Update_Play_Area
		call	Write_Play_Area
		call	Update_Background_Pointers
		call	Update_Scoreboard
		call	Song_Stop
		mov	ax,Sfx_Level_Up		; level-advance jingle
		call	Sfx_Start
		call	Sfx_Wait
		call	Start_Game_Music	; song for the new level
		mov	ax,[QTicks]
		mov	[Due],ax
.exit:		ret

;********************************************************************************
;*      Count the matches and update the score                                  *
;********************************************************************************
Match_Count_Up:	mov	byte [Match_Count],0
		mov	si,Match_Column_1
		mov	cx,Column_Height*5
.l:		lodsb
		test	al,80h
		jz	.n
		inc	byte [Match_Count]
.n:		loop	.l
		mov	al,[Blocks]
		add	al,[Match_Count]
		daa
		mov	[Blocks],al
		mov	al,[Block_Count]
		add	al,[Match_Count]
		mov	[Block_Count],al
		mov	al,[Match_Count]
		cmp	al,4
		jb	.m3
		shl	al,1
		mov	[Match_Count],al
.m3:		mov	al,[Score+1]
		add	al,[Match_Count]
		daa
		mov	[Score+1],al
		mov	al,[Score]
		adc	al,0
		daa
		mov	[Score],al
		ret

;********************************************************************************
;*      Everything's getting blowed up                                          *
;********************************************************************************
Explosions:	mov	byte [Explosion_Counter],0
		mov	ax,Sfx_Explosion
		call	Sfx_Start
.exp0:		mov	si,Match_Column_1
		mov	di,Play_Area+(8*Play_Bytes_Row)-ROW_PAD
		mov	dl,5
.exp1:		push	di
		mov	dh,Column_Height
.exp2:		mov	bl,[Explosion_Counter]
		xor	bh,bh
		shl	bx,1
		mov	bx,[Explosion_Table+bx]
		lodsb
		cmp	al,0FFh
		je	.exp3
		add	di,16*Play_Bytes_Row
		jmp	.exp4
.exp3:		push	si
		mov	si,bx
		call	Put_Block_Play_Area
		pop	si
.exp4:		dec	dh
		jnz	.exp2
		pop	di
		add	di,COL_BYTES
		dec	dl
		jnz	.exp1
		inc	byte [Master_Counter]
		cmp	byte [Explosion_Flag],0
		jne	.e
		call	Animate_Background_Tiles
.e:		call	Write_Play_Area
		inc	byte [Explosion_Counter]
		cmp	byte [Explosion_Counter],8
		jne	.exp0
		ret

Update_Play_Array:
		mov	si,Column_1
		mov	bx,Match_Column_1
		mov	cx,Column_Height*5+1
.l:		mov	al,[bx]
		or	[si],al
		inc	si
		inc	bx
		loop	.l
		ret

;********************************************************************************
;*      Apply play area gravity                                                 *
;********************************************************************************
Play_Area_Gravity:
		mov	byte [Gravity_Flag],0
		mov	si,Column_1+(Column_Height-1)
		mov	dl,Column_Height-1
.pag1:		push	si
		mov	dh,5
.pag2:		cmp	byte [si],0FFh
		jne	.pag3
		mov	al,[si-1]
		cmp	al,0FFh
		je	.pag3
		mov	byte [si-1],0FFh
		mov	[si],al
		inc	byte [Gravity_Flag]
.pag3:		add	si,Column_Height
		dec	dh
		jnz	.pag2
		pop	si
		dec	si
		dec	dl
		jnz	.pag1
		cmp	byte [Gravity_Flag],0
		jne	Play_Area_Gravity
		ret

;********************************************************************************
;*      Update_Play_Area (redraw all blocks into the play buffer)               *
;********************************************************************************
Update_Play_Area:
		mov	byte [Full_Copy],1
		xor	ax,ax
		mov	di,Play_Area+(192*Play_Bytes_Row)
		mov	cx,(8*Play_Bytes_Row)/2
.z1:		mov	[di],ax
		add	di,2
		loop	.z1
		mov	di,Play_Area
		mov	cx,(8*Play_Bytes_Row)/2
.z2:		mov	[di],ax
		add	di,2
		loop	.z2

		mov	bx,Column_1
		mov	di,Play_Area+(8*Play_Bytes_Row)-ROW_PAD
		mov	dl,5
.upa1:		push	di
		mov	dh,Column_Height
.upa2:		mov	si,[Blockset_Pointer]
		mov	al,[bx]
		inc	bx
		cmp	al,0FFh
		jne	.upa3
		cmp	byte [Explosion_Flag],0
		je	.skip
		call	Black_Block
		jmp	.upa4
.skip:		add	di,16*Play_Bytes_Row
		jmp	.upa4
.upa3:		call	Tile_Offset
		add	si,ax
		call	Put_Block_Play_Area
.upa4:		dec	dh
		jnz	.upa2
		pop	di
		add	di,COL_BYTES
		dec	dl
		jnz	.upa1
		ret

Black_Block:	xor	ax,ax
		mov	cx,16
.l:		mov	[di],ax
		mov	[di+2],ax
		add	di,Play_Bytes_Row
		loop	.l
		ret

Tile_Offset:	dec	al			; AL = block 1-6 -> AX = (AL-1) * 64
		xor	ah,ah
		mov	cl,6
		shl	ax,cl
		ret

Move_Piece:	mov	al,[Key_Pressed]
		cmp	al,'L'
		jne	.mp1
		mov	byte [Key_Pressed],0
		mov	al,[Piece_X]
		cmp	al,16			; all the way over to the right already?
		je	.exit
		call	.rowptr
		mov	al,[Piece_X]
		shr	al,1
		shr	al,1
		inc	al
		mov	ah,Column_Height
		mul	ah
		add	bx,ax
		test	byte [bx],80h		; clear to the right?
		jz	.exit
		add	byte [Piece_X],4
		add	word [Piece_Location],COL_BYTES
		jmp	.exit

.mp1:		cmp	al,'J'
		jne	.mp2
		mov	byte [Key_Pressed],0
		mov	al,[Piece_X]
		or	al,al
		jz	.exit
		call	.rowptr
		mov	al,[Piece_X]
		shr	al,1
		shr	al,1
		dec	al
		mov	ah,Column_Height
		mul	ah
		add	bx,ax
		test	byte [bx],80h		; clear to the left?
		jz	.exit
		sub	byte [Piece_X],4
		sub	word [Piece_Location],COL_BYTES
		jmp	.exit

.mp2:		cmp	al,'Z'
		je	.rot
		cmp	al,'I'
		jne	.exit
.rot:		mov	byte [Key_Pressed],0
		mov	al,[Current_Piece+2]	; rotate the three blocks
		mov	ah,[Current_Piece+1]
		mov	[Current_Piece+2],ah
		mov	ah,[Current_Piece]
		mov	[Current_Piece+1],ah
		mov	[Current_Piece],al
.exit:		ret

.rowptr:	mov	al,[Piece_Y]
		add	al,9
		shr	al,1
		shr	al,1
		xor	ah,ah
		mov	bx,Column_1
		add	bx,ax
		ret

;********************************************************************************
;*      Write the Play Area to the screen                                       *
;*      4 buffer lines -> 2 lines in each bank                                  *
;********************************************************************************
Write_Play_Area:
.pace:		mov	ax,[QTicks]
		sub	ax,[Due]
		jns	.late
		cmp	ax,-(LOOP_QTICKS*2)
		jge	.pace
		jmp	.resync
.late:		cmp	ax,8
		jb	.ok
.resync:	mov	ax,[QTicks]
		mov	[Due],ax
.ok:		add	word [Due],LOOP_QTICKS
		call	Wait_Vsync
		mov	si,Play_Area
		mov	di,PA_COL
		mov	bx,Dirty_Groups
		mov	dx,Play_Num_Rows/4
		cmp	byte [Full_Copy],0
		jne	.full
.l:		cmp	byte [bx],0
		jne	.copy
		add	si,4*Play_Bytes_Row
		add	di,160
		inc	bx
		dec	dx
		jnz	.l
		ret
.full:		mov	byte [Full_Copy],0
		mov	ax,-1
.f:		mov	[bx],al
		inc	bx
		dec	dx
		jnz	.f
		mov	bx,Dirty_Groups
		mov	dx,Play_Num_Rows/4
		jmp	.l
.copy:		mov	byte [bx],0
		inc	bx
		mov	cx,Play_Bytes_Row/2	; line 4n   -> bank 0
		rep	movsw
		add	di,2000h-Play_Bytes_Row
		mov	cx,Play_Bytes_Row/2	; line 4n+1 -> bank 1
		rep	movsw
		sub	di,2000h+Play_Bytes_Row-80
		mov	cx,Play_Bytes_Row/2	; line 4n+2 -> bank 0, next row
		rep	movsw
		add	di,2000h-Play_Bytes_Row
		mov	cx,Play_Bytes_Row/2	; line 4n+3 -> bank 1, next row
		rep	movsw
		sub	di,2000h+Play_Bytes_Row-80
		dec	dx
		jnz	.l
		ret

;--------------------------------------------------------------------------------
; Mark play-buffer lines as changed: DI = start in the buffer, CX = lines.
;--------------------------------------------------------------------------------
Mark_Rows:	push	ax
		push	bx
		push	cx
		push	dx
		mov	ax,Play_Bytes_Row
		mul	cx
		mov	bx,di
		sub	bx,Play_Area
		add	ax,bx
		dec	ax
		js	.done
		cmp	ax,Play_Bytes_Row*Play_Num_Rows
		jb	.e
		mov	ax,Play_Bytes_Row*Play_Num_Rows-1
.e:		xor	dx,dx
		mov	cx,4*Play_Bytes_Row
		div	cx
		xchg	ax,bx
		or	ax,ax
		jns	.s
		xor	ax,ax
.s:		xor	dx,dx
		div	cx
		cmp	ax,bx
		ja	.done
		mov	cx,bx
		sub	cx,ax
		inc	cx
		mov	bx,ax
.m:		mov	byte [Dirty_Groups+bx],1
		inc	bx
		loop	.m
.done:		pop	dx
		pop	cx
		pop	bx
		pop	ax
		ret

Clear_Piece:	mov	di,[Piece_Location]
		mov	cx,16*3
		call	Mark_Rows
		xor	ax,ax
.l:		mov	[di],ax
		mov	[di+2],ax
		add	di,Play_Bytes_Row
		loop	.l
		ret

Collision_Detect:
		mov	al,[Piece_X]
		shr	al,1
		shr	al,1
		mov	ah,Column_Height
		mul	ah
		mov	bx,Column_1
		add	bx,ax
		mov	al,[Piece_Y]
		add	al,10
		jns	.ok
		mov	al,0FFh
		ret
.ok:		shr	al,1
		shr	al,1
		xor	ah,ah
		add	bx,ax
		mov	al,[bx]
		ret

;********************************************************************************
;*      Move the piece down                                                     *
;********************************************************************************
Piece_Fall:	cmp	byte [Key_Pressed],'K'
		je	.pf2
		dec	byte [Fall_Speed_Counter]
		jnz	.exit
.pf2:		mov	al,[Fall_Speed]
		mov	[Fall_Speed_Counter],al
		call	Collision_Detect
		test	al,80h
		jnz	.gr1
		call	Put_Piece		; we have a collision
		call	Store_Blocks
		call	Match_Check
		call	Play_Area_Gravity
		call	Update_Play_Area
		call	Check_Array
		ret
.gr1:		cmp	byte [Piece_Y],50	; have we reached the bottom?
		jne	.gr2
		call	Put_Piece
		call	Store_Blocks
		call	Match_Check
		ret
.gr2:		add	word [Piece_Location],Play_Bytes_Row*Fall_Step
		inc	byte [Piece_Y]
.exit:		ret

;********************************************************************************
;*      Store blocks to the array                                               *
;********************************************************************************
Store_Blocks:	mov	al,[Piece_X]
		shr	al,1
		shr	al,1
		mov	ah,Column_Height
		mul	ah
		mov	bx,Column_1
		add	bx,ax
		mov	al,[Piece_Y]
		sub	al,2
		shr	al,1
		shr	al,1
		xor	ah,ah
		add	bx,ax
		mov	ax,[Current_Piece]
		mov	[bx],ax
		mov	al,[Current_Piece+2]
		mov	[bx+2],al
		call	Thud
		call	Pull_Next_Piece
		ret

;********************************************************************************
;*      Put Piece to the play area                                              *
;********************************************************************************
Put_Piece:	mov	di,[Piece_Location]
		mov	bx,Current_Piece
		mov	dl,3
.l:		mov	si,[Blockset_Pointer]
		mov	al,[bx]
		inc	bx
		call	Tile_Offset
		add	si,ax
		call	Put_Block_Play_Area
		dec	dl
		jnz	.l
		ret

Pull_Next_Piece:
		mov	ax,[Next_Piece]
		mov	[Current_Piece],ax
		mov	al,[Next_Piece+2]
		mov	[Current_Piece+2],al
		mov	byte [Piece_X],8
		mov	byte [Piece_Y],2
		mov	word [Piece_Location],Play_Area-ROW_PAD+(COL_BYTES*2)+(2*Play_Bytes_Row*Fall_Step)
		call	Build_Piece
		ret

Clear_Play_Array:
		mov	di,Column_1
		mov	cx,(Column_Height*5+1)/2
		mov	ax,0FFFFh
.l:		mov	[di],ax
		add	di,2
		loop	.l
		ret

;********************************************************************************
;*      Build the next piece and show it                                        *
;********************************************************************************
Build_Piece:	mov	bx,Next_Piece
		mov	dl,3
.bp1:		call	RAND
		and	al,7
		inc	al
		cmp	al,[Difficulty]
		ja	.bp1
		mov	[bx],al
		inc	bx
		dec	dl
		jnz	.bp1

		mov	bx,Next_Piece
		mov	di,SCR(NEXT_COL,NEXT_ROW)
		mov	dl,3
.bp2:		mov	si,[Blockset_Pointer]
		mov	al,[bx]
		inc	bx
		call	Tile_Offset
		add	si,ax
		call	Put_Block
		dec	dl
		jnz	.bp2
		ret

;--------------------------------------------------------------------------------
; Plasma: 10 x 23 tiles of 4x8 pixels, redrawn one band per game loop
;--------------------------------------------------------------------------------
Animate_Background_Tiles:
		mov	al,[Master_Counter]
		and	ax,PLASMA_MASK
		mov	cl,6
		mul	cl
		mov	[Band_Row],ax
		mov	cl,6
		cmp	al,18
		jb	.n6
		mov	cl,5
.n6:		mov	[Band_Rows],cl
		mov	dx,8*Play_Bytes_Row
		mul	dx
		add	ax,Play_Area+(8*Play_Bytes_Row)
		mov	[Band_DI],ax
		mov	di,ax
		mov	al,[Band_Rows]
		xor	ah,ah
		mov	cl,3
		shl	ax,cl
		mov	cx,ax
		call	Mark_Rows
		mov	word [Tile_Col],0
.col:		mov	bx,[Tile_Col]		; block cell: Column_1 + 3 + (col/2)*15 + row/2
		shr	bx,1
		mov	dx,bx
		mov	cl,4
		shl	bx,cl
		sub	bx,dx
		mov	ax,[Band_Row]
		shr	ax,1
		add	bx,ax
		add	bx,Column_1+3
		mov	si,bx
		mov	ax,[Tile_Col]		; step counters: pattern table + (col*2)*23 + row
		mov	cx,46
		mul	cx
		add	ax,[Background_Pattern_Pointer]
		add	ax,[Band_Row]
		mov	bx,ax
		mov	di,[Tile_Col]		; buffer position: 2 bytes a tile
		shl	di,1
		add	di,[Band_DI]
		mov	dl,[Band_Rows]
		xor	dh,dh
.row:		test	byte [si],80h
		jnz	.tile
		add	di,8*Play_Bytes_Row	; a block is here: skip, but count down
		mov	al,[bx]
		sub	al,PLASMA_STEP
		and	al,7
		mov	[bx],al
		jmp	.next
.tile:		mov	al,[bx]
		mov	ah,al
		sub	ah,PLASMA_STEP
		and	ah,0Fh
		mov	[bx],ah
		and	ax,000Fh
		mov	cl,4
		shl	ax,cl			; 16 bytes per tile
		push	si
		mov	si,[Background_Tile_Pointer]
		add	si,ax
%rep 8
		lodsw
		mov	[di],ax
		add	di,Play_Bytes_Row
%endrep
		pop	si
.next:		inc	bx
		xor	dh,1
		jnz	.same
		inc	si
.same:		dec	dl
		jnz	.row
		inc	word [Tile_Col]
		cmp	word [Tile_Col],10
		jb	.col
		ret

Use_Title_Fades:
		mov	word [Fade_Out_Ptr],RGB_Fade_Out_Table
		mov	word [Fade_In_Ptr],RGB_Fade_In_Table
		ret
Use_Play_Fades:
		mov	word [Fade_Out_Ptr],Play_Fade_Out_Table
		mov	word [Fade_In_Ptr],Play_Fade_In_Table
		ret
Fade_Out:	mov	si,[Fade_Out_Ptr]
		jmp	Fade_Common
Fade_In:	mov	si,[Fade_In_Ptr]
Fade_Common:	mov	cx,4
.l:		lodsw
		mov	[Palette_Pointer],ax
		push	si
		push	cx
		call	Set_Color_Palette
		call	Wait_Vsync
		call	Wait_Vsync
		call	Wait_Vsync
		call	Wait_Vsync
		pop	cx
		pop	si
		loop	.l
		ret

;********************************************************************************
;*      Title screen                                                            *
;********************************************************************************
Show_Title_Screen:
		call	Use_Title_Fades
		mov	word [Palette_Pointer],Black_Palette
		call	Set_Color_Palette
		mov	si,Title_LZ
		call	Unpack_Screen
		mov	si,SCR(CRED_COL,CRED_ROW)	; keep the artwork under the credits
		mov	di,Credit_Save
		mov	cx,CRED_W
		mov	dx,CRED_H
		call	Save_Rect
		mov	si,SCR(SHAPE_COL,SHAPE_ROW)	; ... and under the blockset blocks
		mov	di,Shapes_Save
		mov	cx,12
		mov	dx,32
		call	Save_Rect
		mov	byte [Menu_Choice],0
		call	Update_Menu_Text
		call	Title_Shapes
		mov	byte [Credit_Counter],0
		mov	ax,[QTicks]
		mov	[Credit_Due],ax
		call	Title_Credits
		mov	al,4			; title music
		call	Song_Start
		call	Fade_In
		mov	byte [Menu_Shown],0
		mov	byte [Keyboard_DB_Value],8

Title_Loop:	call	RAND
		call	Read_Keyboard
		call	Update_Menu
		call	Wait_Vsync
		call	Title_Credits
		jmp	Title_Loop

Update_Menu:	mov	al,[Menu_Choice]
		cmp	al,[Menu_Shown]
		je	.same
		mov	[Menu_Shown],al
		call	Update_Menu_Text
.same:		jmp	Parse_Input

Update_Menu_Text:			; selected line white, the others light blue
		mov	di,SCR(MENU_COL,MENU_ROW)
		mov	si,String_9
		mov	ah,0
		call	.line
		mov	di,SCR(MENU_COL,MENU_ROW+8)
		mov	si,String_10
		mov	ah,1
		call	.line
		mov	di,SCR(MENU_COL,MENU_ROW+16)
		mov	si,String_11
		mov	ah,2
.line:		mov	al,COL_LBLUE
		cmp	ah,[Menu_Choice]
		jne	.c
		mov	al,COL_WHITE
.c:		jmp	Put_Text_Solid

Parse_Input:	mov	al,[Key_Pressed]
		cmp	al,'I'
		jne	.pi2
		mov	byte [Key_Pressed],0
		cmp	byte [Menu_Choice],0
		je	.pi1
		dec	byte [Menu_Choice]
		jmp	Bloop
.pi1:		ret
.pi2:		cmp	al,'K'
		jne	.pi4
		mov	byte [Key_Pressed],0
		cmp	byte [Menu_Choice],2
		je	.pi1
		inc	byte [Menu_Choice]
		jmp	Bloop
.pi4:		cmp	al,'Z'
		jne	.exit
		mov	byte [Key_Pressed],0
		mov	al,[Menu_Choice]
		or	al,al
		jnz	.pib
		mov	byte [Keyboard_DB_Value],4
		call	Song_Stop
		jmp	Game_Start
.pib:		call	Bloop
		cmp	al,1
		jne	.pi5
		mov	al,[Blockset_Num]
		inc	al
		and	al,Avail_Blocksets
		mov	[Blockset_Num],al
		jmp	Title_Shapes
.pi5:		mov	al,[Difficulty]
		cmp	al,6
		je	.pi6
		inc	al
		mov	[Difficulty],al
		jmp	Title_Shapes
.pi6:		mov	byte [Difficulty],4
		jmp	Title_Shapes
.exit:		ret

; credits (two centred lines, changing every CREDIT_QTICKS)
Title_Credits:	mov	ax,[QTicks]
		sub	ax,[Credit_Due]
		js	.exit
		mov	ax,[QTicks]
		add	ax,CREDIT_QTICKS
		mov	[Credit_Due],ax
		mov	di,SCR(CRED_COL,CRED_ROW)	; put the artwork back first
		mov	si,Credit_Save
		mov	cx,CRED_W
		mov	dx,CRED_H
		call	Restore_Rect
		mov	bl,[Credit_Counter]
		xor	bh,bh
		shl	bx,1
		push	bx
		mov	si,[String_Table+bx]
		mov	di,SCR(0,CRED_ROW)
		mov	al,COL_WHITE
		call	.centred
		pop	bx
		mov	si,[String_Table+bx+2]
		mov	di,SCR(0,CRED_ROW+8)
		mov	al,COL_LBLUE
		call	.centred
		mov	al,[Credit_Counter]
		add	al,2
		cmp	al,CREDIT_ENTRIES
		jb	.s
		xor	al,al
.s:		mov	[Credit_Counter],al
.exit:		ret
.centred:	mov	bx,si			; DI += CRED_COL + CRED_W/2 - length
		add	di,CRED_COL+CRED_W/2
.len:		cmp	byte [bx],0
		je	.go
		inc	bx
		dec	di
		jmp	.len
.go:		jmp	Put_Text

; blockset / difficulty blocks on the title screen
Title_Shapes:	mov	al,[Blockset_Num]
		xor	ah,ah
		mov	cx,BLOCK_BYTES*6
		mul	cx
		add	ax,Block_1
		mov	[Blockset_Pointer],ax
		push	ax
		mov	di,SCR(SHAPE_COL,SHAPE_ROW)
		mov	si,Shapes_Save
		mov	cx,12
		mov	dx,32
		call	Restore_Rect
		pop	si
		xor	dx,dx
.blk:		cmp	dl,[Difficulty]
		jae	.exit
		mov	bx,dx
		shl	bx,1
		mov	di,[TS_Positions+bx]
		call	Put_Block
		inc	dx
		jmp	.blk
.exit:		ret

; copy a screen rectangle to a buffer: SI = screen, DI = buffer, CX = bytes, DX = lines
Save_Rect:
.r:		push	cx
		push	si
.c:		mov	al,[es:si]
		mov	[di],al
		inc	si
		inc	di
		loop	.c
		pop	si
		pop	cx
		NEXTROW	si
		dec	dx
		jnz	.r
		ret

; and back: DI = screen, SI = buffer, CX = width, DX = lines
Restore_Rect:
.r:		push	cx
		push	di
		rep	movsb
		pop	di
		pop	cx
		NEXTROW	di
		dec	dx
		jnz	.r
		ret

;********************************************************************************
;*      Put an 8x16 block (4 bytes x 16 lines) to the Play Area                 *
;*      SI = tile, DI = dest (ends 16 lines further down)                       *
;********************************************************************************
Put_Block_Play_Area:
		mov	cx,16
		call	Mark_Rows
.l:		lodsw
		mov	[di],ax
		lodsw
		mov	[di+2],ax
		add	di,Play_Bytes_Row
		loop	.l
		ret

;********************************************************************************
;*      Put an 8x16 block to the screen: SI = tile, DI = screen offset          *
;********************************************************************************
Put_Block:	mov	cx,16
.l:		movsw
		movsw
		sub	di,4
		NEXTROW	di
		loop	.l
		ret

;********************************************************************************
;*      C64 font, 4x8 cells: DI = screen, SI = string (0 terminated),           *
;*      AL = colour (both nibbles).  Put_Text is see-through,                   *
;*      Put_Text_Solid clears the rest of each cell to black.                   *
;********************************************************************************
Put_Text:	mov	byte [Text_Solid],0
		jmp	Put_Text_Common
Put_Text_Solid:	mov	byte [Text_Solid],1
Put_Text_Common:
		mov	[Text_Colour],al
.pt0:		lodsb
		or	al,al
		jnz	.pt1
		ret
.pt1:		cmp	al,64			; ASCII -> C64 screen code
		jb	.sc
		sub	al,64
.sc:		and	ax,63
		mov	cl,4
		shl	ax,cl			; 16 bytes per glyph
		mov	bx,ax
		add	bx,Font
		push	di
		mov	cx,8
.r:		mov	ax,[bx]			; AX = pixel mask of this line
		mov	dl,[Text_Colour]
		mov	dh,dl
		and	dx,ax
		cmp	byte [Text_Solid],0
		jne	.s
		not	ax
		and	ax,[es:di]
		or	dx,ax
.s:		mov	[es:di],dx
		add	bx,2
		NEXTROW	di
		loop	.r
		pop	di
		add	di,2
		jmp	.pt0

;********************************************************************************
;*      Keyboard                                                                *
;********************************************************************************
Read_Keyboard:	call	Flush_BIOS_Keys
		cmp	byte [KeyDown+01h],0	; ESC = back to DOS
		je	.noesc
		jmp	Quit_Game
.noesc:		cmp	byte [Key_Debounce],0
		je	.rk0
		dec	byte [Key_Debounce]
		ret
.rk0:		mov	si,Key_Map
.next:		lodsb
		or	al,al
		jz	.none
		mov	dl,al
.sc:		lodsb
		or	al,al
		jz	.next
		mov	bl,al
		xor	bh,bh
		cmp	byte [KeyDown+bx],0
		je	.sc
		mov	[Key_Pressed],dl
		cmp	dl,'Z'
		jne	.db
		mov	byte [Key_Debounce],6
		ret
.db:		mov	al,[Keyboard_DB_Value]
		mov	[Key_Debounce],al
		ret
.none:		mov	byte [Key_Pressed],0
		ret

Flush_BIOS_Keys:			; keep the BIOS buffer empty (no beeps)
		push	ax
.l:		mov	ah,1
		int	16h
		jz	.d
		mov	ah,0
		int	16h
		jmp	.l
.d:		pop	ax
		ret

;********************************************************************************
;*      Palette                                                                 *
;********************************************************************************
Set_Color_Palette:
		push	cx
		push	dx
		push	si
		call	Wait_Retrace
		mov	si,[Palette_Pointer]
%ifdef TANDY
		mov	ah,10h
		mov	cx,16
.l:		mov	dx,3DAh
		in	al,dx
		mov	al,ah
		out	dx,al
		lodsb
		mov	dl,0DEh
		out	dx,al
		inc	ah
		loop	.l
		mov	dx,3DAh			; back to normal palette access
		in	al,dx
		xor	al,al
		out	dx,al
%else
		cli
		mov	dx,3DDh
		mov	al,40h			; palette write from colour 0
		out	dx,al
		IODELAY
		mov	dx,3DEh
		mov	cx,32
.l:		lodsb
		out	dx,al
		IODELAY
		loop	.l
		mov	dx,3DDh
		mov	al,80h			; close the session
		out	dx,al
		sti
%endif
		pop	si
		pop	dx
		pop	cx
		ret

Wait_Retrace:	push	ax			; wait until inside vertical retrace
		push	dx
		mov	dx,3DAh
.w:		in	al,dx
		test	al,8
		jz	.w
		pop	dx
		pop	ax
		ret

Wait_Vsync:	push	ax			; wait for the start of the next retrace
		push	dx
		mov	dx,3DAh
.a:		in	al,dx
		test	al,8
		jnz	.a
.b:		in	al,dx
		test	al,8
		jz	.b
		pop	dx
		pop	ax
		ret

;********************************************************************************
;*      Unpack a full screen (pre-interleaved LZ data) to video RAM             *
;********************************************************************************
Unpack_Screen:	xor	di,di
;--------------------------------------------------------------------------------
; LZ decoder.  DS:SI = packed data, ES:DI = destination.
; Control byte, 8 flags LSB first: 1 = literal byte; 0 = match: distance (word),
; length-4 (byte).  Distance 0 ends the data.
;--------------------------------------------------------------------------------
LZ_Decode:	cld
.ctrl:		lodsb
		mov	bl,al
		mov	bh,8
.next:		shr	bl,1
		jnc	.match
		movsb
		jmp	.cnt
.match:		lodsw
		mov	dx,ax
		lodsb
		or	dx,dx
		jz	.done
		mov	cl,al
		xor	ch,ch
		add	cx,4
		push	si
		push	ds
		mov	si,di
		sub	si,dx
		push	es
		pop	ds
		rep	movsb
		pop	ds
		pop	si
.cnt:		dec	bh
		jnz	.next
		jmp	.ctrl
.done:		ret

;---------------------------------------------------------------
; RAND (32-bit LFSR, same sequence logic as the CoCo)
;---------------------------------------------------------------
RAND:		push	cx
		mov	cx,5
.l:		call	RND2
		loop	.l
		mov	al,[RNDMAN]
		xor	ah,ah
		pop	cx
		ret
RND2:		mov	al,[RNDMAN+3]
		mov	ah,al
		and	al,10h
		shr	al,1
		shr	al,1
		shr	al,1
		xor	al,ah
		shr	al,1
		shr	al,1
		rcr	byte [RNDMAN],1
		rcr	byte [RNDMAN+1],1
		rcr	byte [RNDMAN+2],1
		rcr	byte [RNDMAN+3],1
		ret

;********************************************************************************
;*      Interrupt handlers                                                      *
;********************************************************************************
Timer_ISR:	push	ax
		push	bx
		push	si
		push	ds
		mov	ax,cs
		mov	ds,ax
		cld
		add	word [QTicks],4
		call	Snd_Tick
		add	word [Tick_Acc],PIT_DIVISOR
		jc	.chain			; time for the BIOS 18.2 Hz tick
		mov	al,20h
		out	20h,al
		pop	ds
		pop	si
		pop	bx
		pop	ax
		iret
.chain:		pop	ds
		pop	si
		pop	bx
		pop	ax
		jmp	far [cs:Old8]

;********************************************************************************
;*      PC speaker: one music stream and one effect stream (effect wins)         *
;*      Stream = (note, ticks) pairs, note 0 = silence, FFh = end / loop         *
;********************************************************************************
Snd_Tick:	cmp	byte [Mus_On],0
		je	.fx
		dec	byte [Mus_Cnt]
		jnz	.fx
		mov	si,[Mus_Ptr]
.mr:		lodsb
		cmp	al,0FFh
		jne	.mn
		mov	si,[Mus_Loop]
		jmp	.mr
.mn:		mov	[Mus_Note],al
		lodsb
		mov	[Mus_Cnt],al
		mov	[Mus_Ptr],si
.fx:		cmp	word [Sfx_Ptr],0
		je	.out
		dec	byte [Sfx_Cnt]
		jnz	.out
		mov	si,[Sfx_Ptr]
		lodsb
		cmp	al,0FFh
		jne	.fn
		mov	word [Sfx_Ptr],0
		jmp	.out
.fn:		mov	[Sfx_Note],al
		lodsb
		mov	[Sfx_Cnt],al
		mov	[Sfx_Ptr],si
.out:		mov	al,[Sfx_Note]
		cmp	word [Sfx_Ptr],0
		jne	.hold
		xor	al,al
		cmp	byte [Mus_On],0
		je	.hold
		cmp	byte [Mus_Mute],0
		jne	.hold
		mov	al,[Mus_Note]
.hold:		cmp	byte [Snd_Hold],0
		je	.cmp
		xor	al,al
.cmp:		cmp	al,[Spk_Note]
		je	.done
		mov	[Spk_Note],al
		or	al,al
		jnz	.on
		in	al,61h
		and	al,0FCh
		out	61h,al
		ret
.on:		xor	ah,ah
		mov	bx,ax
		shl	bx,1
		mov	al,0B6h
		out	43h,al
		mov	ax,[Note_Divisors+bx]
		out	42h,al
		mov	al,ah
		out	42h,al
		in	al,61h
		or	al,3
		out	61h,al
.done:		ret

Song_Start:	push	ax			; AL = song (0-3 in game, 4 = title)
		push	bx
		mov	bl,al
		xor	bh,bh
		shl	bx,1
		shl	bx,1
		cli
		mov	ax,[Song_Table+bx]
		mov	[Mus_Ptr],ax
		mov	ax,[Song_Table+bx+2]
		mov	[Mus_Loop],ax
		mov	byte [Mus_Cnt],1
		mov	byte [Mus_On],1
		sti
		pop	bx
		pop	ax
		ret

Song_Stop:	mov	byte [Mus_On],0
		ret

Sfx_Start:	cli				; AX = effect stream
		mov	[Sfx_Ptr],ax
		mov	byte [Sfx_Cnt],1
		sti
		ret

Sfx_Wait:	cmp	word [Sfx_Ptr],0	; until the effect has finished
		jne	Sfx_Wait
		ret

Bloop:		push	ax			; title menu: option moved / changed
		mov	ax,Sfx_Bloop
		call	Sfx_Start
		pop	ax
		ret

Thud:		push	ax			; a piece has landed
		mov	ax,Sfx_Thud
		call	Sfx_Start
		pop	ax
		ret

Start_Game_Music:
		mov	al,[Level]		; songs 1-4, one after the other
		and	al,0Fh
		dec	al
		and	al,3
		jmp	Song_Start

Snd_Off:	cli
		mov	byte [Mus_On],0
		mov	word [Sfx_Ptr],0
		mov	byte [Spk_Note],0
		in	al,61h
		and	al,0FCh
		out	61h,al
		sti
		ret

Kbd_ISR:	push	ax
		push	bx
		in	al,60h
		mov	bl,al
		and	bl,7Fh
		mov	bh,0
		test	al,80h
		mov	al,1
		jz	.down
		mov	al,0
.down:		cmp	bl,32h			; M (new press): music on/off
		jne	.st
		cmp	al,[cs:KeyDown+bx]
		jbe	.st
		xor	byte [cs:Mus_Mute],1
.st:		mov	[cs:KeyDown+bx],al
		pop	bx
		pop	ax
		jmp	far [cs:Old9]

Break_ISR:	iret

;********************************************************************************
;*      DATA                                                                    *
;********************************************************************************
Old8		dd	0
Old9		dd	0
Old1B		dd	0
OldMode		db	3
QTicks		dw	0
Due		dw	0
Tick_Acc	dw	0
GO_Count	dw	0
Mus_Ptr		dw	0
Mus_Loop	dw	0
Sfx_Ptr		dw	0
Mus_On		db	0
Mus_Cnt		db	0
Mus_Note	db	0
Mus_Mute	db	0
Sfx_Cnt		db	0
Sfx_Note	db	0
Spk_Note	db	0
Snd_Hold	db	0
RNDMAN		db	12h,34h,56h,78h

Counter_1	db	0
Counter_3	db	0
Counter_4	db	0
Palette_Pointer	dw	0
Master_Counter	db	0
Key_Pressed	db	0
Key_Debounce	db	0
Menu_Choice	db	0
Next_Piece	db	0,0,0
Current_Piece	db	0,0,0
Piece_Y		db	0
Piece_X		db	0
Piece_Location	dw	0
Difficulty	db	0
Fall_Speed	db	0
Fall_Speed_Counter db	0
Blockset_Num	db	0
Blockset_Pointer dw	0
Match_Flag	db	0
Gravity_Flag	db	0
Explosion_Flag	db	0
Match_Count	db	0
Keyboard_DB_Value db	0
Background_Tile_Pointer dw 0
Background_Pattern_Pointer dw 0
Score		db	0,0		; BCD, high byte first
Level		db	0
Blocks		db	0
Block_Count	db	0
Explosion_Counter db	0
Credit_Counter	db	0
Text_Solid	db	0
Text_Colour	db	0
Menu_Shown	db	0FFh
		align	2
Credit_Due	dw	0
Full_Copy	db	1
Band_Rows	db	0
		align	2
Band_Row	dw	0
Band_DI		dw	0
Tile_Col	dw	0
Dirty_Groups	times Play_Num_Rows/4 db 0

; keyboard: character, scan codes, 0
Key_Map		db	'K',25h,50h,0		; K / cursor down = drop
		db	'I',17h,48h,0		; I / cursor up = rotate
		db	'Z',2Ch,1Ch,0		; Z / Enter = rotate / select
		db	'J',24h,4Bh,0		; J / cursor left
		db	'L',26h,4Dh,0		; L / cursor right
		db	'_',39h,0		; space bar = pause
		db	0
KeyDown		times 128 db 0

String_21	db	"PAUSED",0
String_Score	db	"0000",0
String_Level	db	"00",0
String_Blocks	db	"00",0
String_12	db	"GAME",0
String_13	db	"OVER",0
String_9	db	"START GAME     ",0
String_10	db	"CHANGE BLOCKSET",0
String_11	db	"SET DIFFICULTY ",0

String_Table	dw	String_1,String_2,String_3,String_4,String_5,String_6
		dw	Music_Credit,Composer_Name,String_7,String_8
CREDIT_ENTRIES	equ	($-String_Table)/2
String_1	db	"ORIGINAL GAME",0
String_2	db	"DAVID MURRAY",0
String_3	db	"TANDY 1000 PORT",0
String_4	db	"PAUL SHOEMAKER",0
String_5	db	"C64 PIXEL ART",0
String_6	db	"PIOTR RADECKI",0
Music_Credit	db	"ORIGINAL MUSIC",0
Composer_Name	db	"NOELLE AMELIE AMAN",0
String_7	db	"OLIVETTI PC1 PORT",0
String_8	db	"RETRO ERIK",0

		align	2
TS_Positions	dw	SCR(SHAPE_COL,SHAPE_ROW),SCR(SHAPE_COL+4,SHAPE_ROW),SCR(SHAPE_COL+8,SHAPE_ROW)
		dw	SCR(SHAPE_COL,SHAPE_ROW+16),SCR(SHAPE_COL+4,SHAPE_ROW+16),SCR(SHAPE_COL+8,SHAPE_ROW+16)
Explosion_Table	dw	Explosion_1,Explosion_1,Explosion_2,Explosion_2,Explosion_3,Explosion_3,Explosion_4,Explosion_5
RGB_Fade_Out_Table dw	RGB_Fade_1,RGB_Fade_2,RGB_Fade_3,Black_Palette
RGB_Fade_In_Table  dw	RGB_Fade_3,RGB_Fade_2,RGB_Fade_1,RGB_Palette
Play_Fade_Out_Table dw	Play_Fade_1,Play_Fade_2,Play_Fade_3,Black_Palette
Play_Fade_In_Table  dw	Play_Fade_3,Play_Fade_2,Play_Fade_1,Play_Palette
Fade_Out_Ptr	dw	RGB_Fade_Out_Table
Fade_In_Ptr	dw	RGB_Fade_In_Table
; level shades of the dim plasma colour (Tandy: CGA index + pad; PC1: R, G<<4|B)
%ifdef TANDY
Plasma_Shades	db	8,0, 1,0, 8,0, 8,0, 8,0, 8,0, 8,0, 8,0
%else
Plasma_Shades	db	1,11h, 0,02h, 1,11h, 1,11h, 1,11h, 1,11h, 1,11h, 1,11h
%endif

%include "build/palette.inc"

Font:		incbin	"build/font.bin"	; 64 glyphs x 8 lines x 2 bytes (mask)
Block_Tiles:	incbin	"build/blocks.bin"	; 5 explosion frames, then 4 sets x 6 blocks
Block_1		equ	Block_Tiles+(BLOCK_BYTES*5)
Explosion_1	equ	Block_Tiles
Explosion_2	equ	Block_Tiles+(1*BLOCK_BYTES)
Explosion_3	equ	Block_Tiles+(2*BLOCK_BYTES)
Explosion_4	equ	Block_Tiles+(3*BLOCK_BYTES)
Explosion_5	equ	Block_Tiles+(4*BLOCK_BYTES)

%include "build/plasma.inc"		; BG_Level_Tiles + Background_Pattern_Tables
%include "build/sound.inc"		; Song_Table, Note_Divisors, songs, Sfx_*

Title_LZ:	incbin	"build/title.lz"
Play_LZ:	incbin	"build/play.lz"

; ---- uninitialised (not stored in the COM file) ----
		section	.bss
		alignb	2
Credit_Save	resb	CRED_W*CRED_H
Shapes_Save	resb	12*32
Column_1	resb	Column_Height
Column_2	resb	Column_Height
Column_3	resb	Column_Height
Column_4	resb	Column_Height
Column_5	resb	Column_Height
		resb	1
Match_Column_1	resb	Column_Height*5
		resb	1
FlashTab	resb	256
		alignb	2
Play_Area_Head	resb	ROW_PAD
Play_Area	resb	Play_Bytes_Row*Play_Num_Rows
Code_End:
