; ============================================================
; Lab3_Postlab.asm
; Fernando Guzman
; 24734
´; Programación de microcontroladores 1
; Laboratorio 3 – Interrupciones + Timer0 + Display 7seg (POSTLAB)
;
; Lo que hace este programa:
;   - Contador binario 4 bits con botones (PreLab) en PB0-PB3
;   - Contador de décadas (unidades y decenas) con Timer0
;   - Muestra unidades y decenas en un display 7 segmentos
;     multiplexado con transistores en PC2 y PC3
;   - Cuenta hasta 60 segundos y se reinicia
;
; Conexiones:
;   PB0-PB3  → 4 LEDs (contador por botón)
;   PC4      → Botón B1 (incrementar), pull-up interno
;   PC5      → Botón B2 (decrementar), pull-up interno
;   PC2      → Transistor de unidades (segundos)
;   PC3      → Transistor de decenas
;   PD0-PD6  → Display 7 segmentos (segmentos a-g)
; ============================================================

.include "M328PDEF.inc"

; ============================================================
; SEGMENTO DE DATOS – variables en RAM
; ============================================================
.dseg

CONT_BTN:   .byte 1    ; Contador de botones (4 bits para LEDs)
ESTADO_BTN: .byte 1    ; Estado anterior de botones (para detectar flancos)

CONT_UNI:   .byte 1    ; Contador de unidades (0-9)
CONT_DEC:   .byte 1    ; Contador de decenas (0-5)
TICKS:      .byte 1    ; Contador de interrupciones del Timer0 (para 1 segundo)
FLAG_MUX:   .byte 1    ; Flag para multiplexado (0=unidades, 1=decenas)

; ============================================================
; SEGMENTO DE CÓDIGO
; ============================================================
.cseg

; --- Tabla de vectores de interrupción ---
.org 0x0000
    RJMP INICIO              ; Reset

.org 0x0008
    RJMP ISR_BOTONES         ; PCINT1 (cambio en PC4 o PC5)

.org 0x0020
    RJMP ISR_TIMER0          ; Timer0 Overflow (~10ms)

; --- Tabla del display de 7 segmentos (cátodo común) ---
; Bits: gfedcba (PD6=g, PD5=f, PD4=e, PD3=d, PD2=c, PD1=b, PD0=a)
tabla7seg:
    .DB 0x3F, 0x06, 0x5B, 0x4F   ; 0, 1, 2, 3
    .DB 0x66, 0x6D, 0x7D, 0x07   ; 4, 5, 6, 7
    .DB 0x7F, 0x6F               ; 8, 9

; ============================================================
; INICIO: Configuración del sistema
; ============================================================
INICIO:

    ; --- Stack Pointer ---
    LDI  R16, LOW(RAMEND)
    OUT  SPL, R16
    LDI  R16, HIGH(RAMEND)
    OUT  SPH, R16

    ; --- Apagar UART para no interferir con PD0/PD1 ---
    LDI  R16, 0x00
    STS  UCSR0B, R16

    ; --- PUERTO B (salidas para los 4 LEDs) ---
    LDI  R16, 0b00001111      ; PB0-PB3 salidas
    OUT  DDRB, R16
    CLR  R16
    OUT  PORTB, R16           ; LEDs apagados

    ; --- PUERTO C (PC2-PC3 salidas, PC4-PC5 entradas) ---
    LDI  R16, 0b00001100      ; PC2 y PC3 como salidas (transistores)
    OUT  DDRC, R16
    LDI  R16, 0b00110000      ; Pull-ups en PC4 y PC5 (botones)
    OUT  PORTC, R16           ; Transistores apagados (0)
    
    ; --- PUERTO D (salidas para display 7 segmentos) ---
    LDI  R16, 0b01111111      ; PD0-PD6 salidas
    OUT  DDRD, R16
    CLR  R16
    OUT  PORTD, R16           ; Display apagado

    ; --- CONFIGURAR TIMER0 (10ms) ---
    LDI  R16, 0x00
    OUT  TCCR0A, R16          ; Modo normal
    
    LDI  R16, 0x05            ; Prescaler 1024
    OUT  TCCR0B, R16
    
    LDI  R16, 100             ; TCNT0 = 100 (para ~10ms)
    OUT  TCNT0, R16

    ; Habilitar interrupción Timer0 overflow
    LDI  R16, (1<<TOIE0)
    STS  TIMSK0, R16

    ; --- CONFIGURAR INTERRUPCIONES PCINT (botones) ---
    LDI  R16, (1<<PCINT12)|(1<<PCINT13)  ; PC4 y PC5
    STS  PCMSK1, R16
    
    LDI  R16, (1<<PCIE1)
    STS  PCICR, R16

    ; --- HABILITAR INTERRUPCIONES GLOBALES ---
    SEI

    ; --- INICIALIZAR VARIABLES EN RAM ---
    CLR  R16
    STS  CONT_BTN, R16        ; Contador botones = 0
    STS  CONT_UNI, R16        ; Unidades = 0
    STS  CONT_DEC, R16        ; Decenas = 0
    STS  TICKS, R16           ; Ticks = 0
    STS  FLAG_MUX, R16        ; Flag multiplexado = 0 (unidades)

    IN   R16, PINC
    ANDI R16, 0b00110000
    STS  ESTADO_BTN, R16

; ============================================================
; LOOP PRINCIPAL
; Solo actualiza LEDs, el display se maneja en ISR_TIMER0
; ============================================================
LOOP:

    ; --- Mostrar LEDs del contador por botón ---
    LDS  R16, CONT_BTN
    ANDI R16, 0x0F
    OUT  PORTB, R16

    RJMP LOOP

; ============================================================
; ISR_BOTONES: Interrupción por cambio en PC4 o PC5
; Detecta solo flancos de bajada (botón presionado)
; ============================================================
ISR_BOTONES:
    PUSH R16
    PUSH R17
    IN   R16, SREG
    PUSH R16

    ; Leer estado actual
    IN   R16, PINC
    ANDI R16, 0b00110000      ; Solo PC4 y PC5
    LDS  R17, ESTADO_BTN      ; Estado anterior

    ; Verificar B1 (PC4) - INCREMENTAR
    SBRS R17, 4               ; ¿Anterior era 1?
    RJMP CHECK_DEC
    SBRC R16, 4               ; ¿Actual es 0?
    RJMP CHECK_DEC
    ; Botón presionado - incrementar
    LDS  R17, CONT_BTN
    INC  R17
    ANDI R17, 0x0F
    STS  CONT_BTN, R17

CHECK_DEC:
    ; Verificar B2 (PC5) - DECREMENTAR
    LDS  R17, ESTADO_BTN
    SBRS R17, 5               ; ¿Anterior era 1?
    RJMP GUARDAR_ESTADO
    SBRC R16, 5               ; ¿Actual es 0?
    RJMP GUARDAR_ESTADO
    ; Botón presionado - decrementar
    LDS  R17, CONT_BTN
    DEC  R17
    ANDI R17, 0x0F
    STS  CONT_BTN, R17

GUARDAR_ESTADO:
    STS  ESTADO_BTN, R16

    POP  R16
    OUT  SREG, R16
    POP  R17
    POP  R16
    RETI

; ============================================================
; ISR_TIMER0: Interrupción por overflow del Timer0 (~10ms)
; Funciones:
;   1. Multiplexado de displays (unidades/decenas)
;   2. Control del tiempo para el contador de 60 segundos
; ============================================================
ISR_TIMER0:
    PUSH R16
    PUSH R17
    IN   R16, SREG
    PUSH R16

    ; Recargar Timer0 para mantener 10ms exactos
    LDI  R16, 100
    OUT  TCNT0, R16

    ; ========================================================
    ; MULTIPLEXADO DE DISPLAYS
    ; Alterna entre mostrar unidades y decenas cada 10ms
    ; ========================================================
    LDS  R16, FLAG_MUX
    CPI  R16, 0
    BRNE  MOSTRAR_DECENAS

    ; --- Mostrar UNIDADES ---
    CBI  PORTC, PORTC2        ; Apagar transistor unidades
    CBI  PORTC, PORTC3        ; Apagar transistor decenas
    
    LDS  R16, CONT_UNI        ; Cargar valor de unidades
    CALL  DISPLAY_VALOR       ; Convertir y mostrar en PORTD
    
    SBI  PORTC, PORTC2        ; Encender transistor de unidades
    LDI  R16, 1
    STS  FLAG_MUX, R16        ; Próxima vez mostrar decenas
    RJMP  CHECK_SEGUNDO

MOSTRAR_DECENAS:
    ; --- Mostrar DECENAS ---
    CBI  PORTC, PORTC2        ; Apagar transistor unidades
    CBI  PORTC, PORTC3        ; Apagar transistor decenas
    
    LDS  R16, CONT_DEC        ; Cargar valor de decenas
    CALL  DISPLAY_VALOR       ; Convertir y mostrar en PORTD
    
    SBI  PORTC, PORTC3        ; Encender transistor de decenas
    CLR  R16
    STS  FLAG_MUX, R16        ; Próxima vez mostrar unidades

    ; ========================================================
    ; CONTROL DE TIEMPO (1 segundo)
    ; ========================================================
CHECK_SEGUNDO:
    LDS  R16, TICKS
    INC  R16
    STS  TICKS, R16
    
    CPI  R16, 100             ; ¿100 ticks = 1 segundo?
    BRNE FIN_TMR0

    ; --- Ha pasado 1 segundo ---
    CLR  R16
    STS  TICKS, R16           ; Reiniciar contador de ticks

    ; Incrementar unidades
    LDS  R16, CONT_UNI
    INC  R16
    CPI  R16, 10
    BRNE GUARDAR_UNI
    
    ; Llegó a 10 - incrementar decenas y reiniciar unidades
    CLR  R16
    STS  CONT_UNI, R16
    
    LDS  R16, CONT_DEC
    INC  R16
    CPI  R16, 6               ; ¿Llegó a 60 segundos?
    BRNE GUARDAR_DEC
    
    ; Llegó a 60 - reiniciar ambos contadores
    CLR  R16
    STS  CONT_DEC, R16
    STS  CONT_UNI, R16
    RJMP FIN_TMR0

GUARDAR_DEC:
    STS  CONT_DEC, R16
    RJMP FIN_TMR0

GUARDAR_UNI:
    STS  CONT_UNI, R16

FIN_TMR0:
    POP  R16
    OUT  SREG, R16
    POP  R17
    POP  R16
    RETI

; ============================================================
; DISPLAY_VALOR: Subrutina para mostrar un valor en el display
; Entrada: R16 = valor a mostrar (0-9)
; Salida:  Puerto D con el patrón de segmentos
; ============================================================
DISPLAY_VALOR:
    PUSH R16
    PUSH ZH
    PUSH ZL
    
    ANDI R16, 0x0F            ; Asegurar que sea 4 bits
    
    ; Apuntar a la tabla en Flash
    LDI  ZH, HIGH(tabla7seg<<1)
    LDI  ZL, LOW(tabla7seg<<1)
    
    ADD  ZL, R16
    CLR  R17
    ADC  ZH, R17
    
    LPM  R16, Z               ; Leer patrón de la tabla
    OUT  PORTD, R16           ; Mostrar en display
    
    POP  ZL
    POP  ZH
    POP  R16
    RET
