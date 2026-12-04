.equ FB,       0x20000000
.equ PRESENT,  0x21001008
.equ CLEAR,    0x2100100c
.equ KEY_HELD, 0x40000028
.equ WIDTH,  128
.equ HEIGHT, 96

.equ WHITE,    1
.equ BLACK,    0
.equ GREEN,    3
.equ YELLOW,   5
.equ OFFLINE_COLOR, 2
.equ REQUEST_COLOR, 2

.equ SERVER_COUNT,   3
.equ MAX_QUEUE,      4
.equ SERVICE_FRAMES, 120
.equ BURST_SIZE,     20
.equ REQUEST_SLOT_SIZE, 12

.equ REQUEST_START_X, 63
.equ REQUEST_START_Y, 7
.equ ROUTE_Y,         19
.equ QUEUE_Y,         85
.equ REQUEST_RADIUS,  3
.equ QUEUE_RADIUS,    2
.equ QUEUE_SPACING,   5
.equ RECTANGLE_COUNT, 10
.equ DIGIT_ZERO,      8

.data
.align 2

# Each rectangle: x, y, width, height, color.
rectangles:
    # Request routes. Each branch reaches the top of its server.
    .word 25, 19, 77,  1, BLACK
    .word 25, 19,  1, 29, BLACK
    .word 63, 13,  1, 35, BLACK
    .word 101,19,  1, 29, BLACK

    # Server bodies
    .word 14, 48, 23, 32, BLACK
    .word 52, 48, 23, 32, BLACK
    .word 90, 48, 23, 32, BLACK

    # Fixed upper stripes. The lower stripes show each server's status.
    .word 14, 55, 23, 2, GREEN
    .word 52, 55, 23, 2, GREEN
    .word 90, 55, 23, 2, GREEN

# Three-pixel-wide, five-pixel-high font.
# Glyph indices: S=0, E=1, R=2, V=3, space=4, D=5, O=6, P=7, digits=8..17.
font:
    .byte 7, 4, 7, 1, 2       # S
    .byte 7, 4, 6, 4, 7       # E
    .byte 6, 5, 6, 5, 5       # R
    .byte 5, 5, 5, 5, 2       # V
    .byte 0, 0, 0, 0, 0       # space
    .byte 6, 5, 5, 5, 6       # D
    .byte 7, 5, 5, 5, 7       # O
    .byte 6, 5, 6, 4, 4       # P
    .byte 2, 5, 5, 5, 2       # 0
    .byte 2, 6, 2, 2, 7       # 1
    .byte 6, 1, 2, 4, 7       # 2
    .byte 6, 1, 2, 1, 6       # 3
    .byte 5, 5, 7, 1, 1       # 4
    .byte 7, 4, 6, 1, 6       # 5
    .byte 3, 4, 7, 5, 7       # 6
    .byte 7, 1, 2, 2, 2       # 7
    .byte 7, 5, 7, 5, 7       # 8
    .byte 7, 5, 7, 1, 6       # 9

labels:
    .byte 0, 1, 2, 3, 1, 2, 4, DIGIT_ZERO+1   # SERVER 1
    .byte 0, 1, 2, 3, 1, 2, 4, DIGIT_ZERO+2   # SERVER 2
    .byte 0, 1, 2, 3, 1, 2, 4, DIGIT_ZERO+3   # SERVER 3
dropped_label:
    .byte 5, 2, 6, 7, 7, 1, 5                 # DROPPED

.align 2
server_x:
    .word 25, 63, 101

server_down:
    .word 0, 0, 0            # One flag per server. All start online.
queue_counts:
    .word 0, 0, 0
reserved_counts:
    .word 0, 0, 0            # Incoming requests per server.
next_server:
    .word 0
service_elapsed:
    .word 0, 0, 0            # Elapsed processing frames for each server.
held_control_key:
    .word 0
pending_requests:
    .word 0
dropped_requests:
    .word 0

# Six movement slots. Each holds a server index (-1 if free), x, and y.
request_slots:
    .word -1, 0, 0
    .word -1, 0, 0
    .word -1, 0, 0
    .word -1, 0, 0
    .word -1, 0, 0
    .word -1, 0, 0
request_slots_end:

.text
.globl main

main:
frame_loop:
    jal ra, poll_controls
    # Process existing requests before adding arrivals for this frame.
    jal ra, service_queues
    jal ra, update_requests
    jal ra, try_start_request

    jal ra, draw_static_scene
    jal ra, draw_active_requests
    jal ra, draw_server_status
    jal ra, draw_drop_counter
    jal ra, present_screen
    j frame_loop

# Add requests with R or B, or toggle servers with 1 through 3.
poll_controls:
    li t0, KEY_HELD
    lw t1, 0(t0)
    ori t1, t1, 32            # Fold uppercase ASCII to lowercase.
    la t0, held_control_key
    lw t2, 0(t0)
    beq t1, t2, poll_key_done

    li t2, 114               # ASCII 'r'
    li t3, 1
    beq t1, t2, submit_requests
    li t2, 98                # ASCII 'b'
    li t3, BURST_SIZE
    beq t1, t2, submit_requests

    addi t2, t1, -49          # ASCII '1' maps to server index 0.
    li t3, SERVER_COUNT
    bgeu t2, t3, release_control_key

    sw t1, 0(t0)
    slli t2, t2, 2
    la t0, server_down
    add t0, t0, t2
    lw t1, 0(t0)
    xori t1, t1, 1
    sw t1, 0(t0)
    ret

submit_requests:
    sw t1, 0(t0)

    la t0, pending_requests
    lw t1, 0(t0)
    add t1, t1, t3
    sw t1, 0(t0)
poll_key_done:
    ret

release_control_key:
    sw zero, 0(t0)
    ret

# Wait for a free movement slot, then assign the next pending request.
# Skip offline servers and servers whose queue slots are all taken.
try_start_request:
    la t0, pending_requests
    lw t1, 0(t0)
    beqz t1, start_request_done

    la a0, request_slots
    la t2, request_slots_end
find_free_slot:
    lw t3, 0(a0)
    bltz t3, assign_request
    addi a0, a0, REQUEST_SLOT_SIZE
    bne a0, t2, find_free_slot
    ret

assign_request:
    # Consume one pending request even if no server can accept it.
    addi t1, t1, -1
    sw t1, 0(t0)

    la t0, next_server
    lw t1, 0(t0)
    li t2, SERVER_COUNT      # Number of servers left to check.
    li t3, SERVER_COUNT
    la t4, queue_counts
    la t5, reserved_counts
    li a1, MAX_QUEUE
    la a5, server_down
find_open_server:
    slli t6, t1, 2
    add a2, a5, t6
    lw a2, 0(a2)
    bnez a2, try_next_server

    add a2, t4, t6
    lw a2, 0(a2)
    add a3, t5, t6
    lw a4, 0(a3)
    add a2, a2, a4
    blt a2, a1, start_request
try_next_server:
    addi t1, t1, 1
    remu t1, t1, t3
    addi t2, t2, -1
    bnez t2, find_open_server

    # No online server has space. Saturate the drop counter on overflow.
    la t0, dropped_requests
    lw t1, 0(t0)
    addi t1, t1, 1
    beqz t1, start_request_done
    sw t1, 0(t0)
start_request_done:
    ret

start_request:
    addi a4, a4, 1
    sw a4, 0(a3)
    sw t1, 0(a0)
    addi t1, t1, 1
    remu t1, t1, t3
    sw t1, 0(t0)

    li t1, REQUEST_START_X
    li t2, REQUEST_START_Y
    sw t1, 4(a0)
    sw t2, 8(a0)
    ret

# Advance every moving request along its own route.
update_requests:
    la t0, request_slots
    la t6, request_slots_end
update_request_slot:
    lw t1, 0(t0)
    bltz t1, update_next_slot

    lw t2, 8(t0)
    li t3, ROUTE_Y
    blt t2, t3, request_move_down

    slli t1, t1, 2
    la t3, server_x
    add t3, t3, t1
    lw t3, 0(t3)
    lw t4, 4(t0)
    blt t4, t3, request_move_right
    blt t3, t4, request_move_left

    li t3, QUEUE_Y
    blt t2, t3, request_move_down

    # Convert the reservation into a queued request and free the movement slot.
    la t3, reserved_counts
    add t3, t3, t1
    lw t4, 0(t3)
    addi t4, t4, -1
    sw t4, 0(t3)
    la t3, queue_counts
    add t3, t3, t1
    lw t4, 0(t3)
    addi t4, t4, 1
    sw t4, 0(t3)
    li t1, -1
    sw t1, 0(t0)

update_next_slot:
    addi t0, t0, REQUEST_SLOT_SIZE
    bne t0, t6, update_request_slot
    ret

request_move_down:
    addi t2, t2, 1
    sw t2, 8(t0)
    j update_next_slot

request_move_right:
    addi t4, t4, 1
    sw t4, 4(t0)
    j update_next_slot

request_move_left:
    addi t4, t4, -1
    sw t4, 4(t0)
    j update_next_slot

# Advance each online, busy server's timer. Offline timers stay paused.
service_queues:
    la t0, queue_counts
    la t1, service_elapsed
    la t6, server_down
    li t2, SERVER_COUNT
    li t3, SERVICE_FRAMES
service_server_loop:
    lw t4, 0(t6)
    bnez t4, service_next_server

    lw t4, 0(t0)
    beqz t4, service_next_server
    lw t5, 0(t1)
    addi t5, t5, 1
    blt t5, t3, save_service_timer

    # The next request can start immediately if this server still has work.
    addi t4, t4, -1
    sw t4, 0(t0)
    li t5, 0
save_service_timer:
    sw t5, 0(t1)
service_next_server:
    addi t0, t0, 4
    addi t1, t1, 4
    addi t6, t6, 4
    addi t2, t2, -1
    bnez t2, service_server_loop
    ret

# Clear each frame so moving requests leave no old pixels behind.
draw_static_scene:
    li t0, CLEAR
    li t1, WHITE
    sw t1, 0(t0)

    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    sw s2, 0(sp)

    la s0, rectangles
    li s1, RECTANGLE_COUNT

rectangle_loop:
    lw a0, 0(s0)
    lw a1, 4(s0)
    lw a2, 8(s0)
    lw a3, 12(s0)
    lw a4, 16(s0)
    jal ra, draw_rectangle

    addi s0, s0, 20
    addi s1, s1, -1
    bnez s1, rectangle_loop

    la s0, labels
    li s1, SERVER_COUNT
    li s2, 10

label_loop:
    mv a0, s2
    li a1, 90
    mv a2, s0
    li a3, 8
    jal ra, draw_label

    addi s0, s0, 8
    addi s2, s2, 38
    addi s1, s1, -1
    bnez s1, label_loop

    lw ra, 12(sp)
    lw s0, 8(sp)
    lw s1, 4(sp)
    lw s2, 0(sp)
    addi sp, sp, 16
    ret

# Draw each server's lower status stripe, arrived dots, and reservation rings.
draw_server_status:
    addi sp, sp, -32
    sw ra, 28(sp)
    sw s0, 24(sp)
    sw s1, 20(sp)
    sw s2, 16(sp)
    sw s3, 12(sp)

    li s0, 0                  # Server index.

queue_server_loop:
    li t0, SERVER_COUNT
    bge s0, t0, queue_draw_done

    slli t0, s0, 2
    la t1, queue_counts
    add t1, t1, t0
    lw s1, 0(t1)              # Number of arrived requests.

    la t1, reserved_counts
    add t1, t1, t0
    lw s3, 0(t1)
    add s3, s3, s1            # Number of occupied slots to draw.

    la t1, server_x
    add t1, t1, t0
    lw s2, 0(t1)

    la t1, server_down
    add t1, t1, t0
    lw t2, 0(t1)

    addi a0, s2, -11          # Left edge of the server.
    li a1, 65                 # Lower stripe.
    li a2, 23
    li a3, 2
    li a4, OFFLINE_COLOR
    bnez t2, draw_status_stripe
    li a4, GREEN
    beqz s1, draw_status_stripe
    li a4, YELLOW
draw_status_stripe:
    jal ra, draw_rectangle

    beqz s3, queue_next_server
    addi s2, s2, -7           # First dot sits left of the server's center.

queue_dot_loop:
    mv a0, s2
    li a1, QUEUE_Y
    li a2, QUEUE_RADIUS
    li a3, REQUEST_COLOR
    jal ra, draw_circle

    beqz s1, hollow_queue_dot
    addi s1, s1, -1
    j next_queue_dot

hollow_queue_dot:
    mv a0, s2
    li a1, QUEUE_Y
    li a2, 1
    li a3, WHITE
    jal ra, draw_circle

next_queue_dot:
    addi s2, s2, QUEUE_SPACING
    addi s3, s3, -1
    bnez s3, queue_dot_loop

queue_next_server:
    addi s0, s0, 1
    j queue_server_loop

queue_draw_done:
    lw ra, 28(sp)
    lw s0, 24(sp)
    lw s1, 20(sp)
    lw s2, 16(sp)
    lw s3, 12(sp)
    addi sp, sp, 32
    ret

draw_drop_counter:
    addi sp, sp, -16
    sw ra, 12(sp)

    li a0, 3
    li a1, 2
    la a2, dropped_label
    li a3, 7
    jal ra, draw_label

    # Build the decimal glyphs backward. A 32-bit count needs at most 10.
    la t0, dropped_requests
    lw t0, 0(t0)
    li t1, 10
    addi a2, sp, 10
    li a3, 0
drop_counter_digit:
    remu t2, t0, t1
    addi t2, t2, DIGIT_ZERO
    addi a2, a2, -1
    sb t2, 0(a2)
    addi a3, a3, 1
    divu t0, t0, t1
    bnez t0, drop_counter_digit

    li a0, 3
    li a1, 8
    jal ra, draw_label

    lw ra, 12(sp)
    addi sp, sp, 16
    ret

draw_active_requests:
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)

    la s0, request_slots
    la s1, request_slots_end
draw_request_slot:
    lw t0, 0(s0)
    bltz t0, draw_next_slot

    lw a0, 4(s0)
    lw a1, 8(s0)
    li a2, REQUEST_RADIUS
    li a3, REQUEST_COLOR
    jal ra, draw_circle

draw_next_slot:
    addi s0, s0, REQUEST_SLOT_SIZE
    bne s0, s1, draw_request_slot
    lw ra, 12(sp)
    lw s0, 8(sp)
    lw s1, 4(sp)
    addi sp, sp, 16
    ret

# ------------------------------------------------------------
# present_screen
# Display the current framebuffer.
# ------------------------------------------------------------
present_screen:
    li t0, PRESENT
    li t1, 1
    sw t1, 0(t0)
    ret

draw_rectangle:
    li t0, WIDTH
    mul t1, a1, t0
    add t1, t1, a0
    li t2, FB
    add t1, t1, t2

    mv t3, a3

rectangle_row:
    mv t4, t1
    mv t5, a2

rectangle_pixel:
    sb a4, 0(t4)
    addi t4, t4, 1
    addi t5, t5, -1
    bnez t5, rectangle_pixel

    addi t1, t1, WIDTH
    addi t3, t3, -1
    bnez t3, rectangle_row
    ret




draw_circle:
    bltz a2, circle_done

    mul t6, a2, a2         # radius squared
    neg t0, a2             # dy = -radius

circle_row:
    neg t1, a2             # dx = -radius

circle_pixel:
    mul t2, t0, t0
    mul t3, t1, t1
    add t2, t2, t3
    bgt t2, t6, circle_next

    # Check y coordinate.
    add t2, a1, t0
    li t4, HEIGHT
    bgeu t2, t4, circle_next

    # Check x coordinate.
    add t3, a0, t1
    li t4, WIDTH
    bgeu t3, t4, circle_next

    # Address = FB + y * WIDTH + x.
    mul t2, t2, t4
    add t2, t2, t3
    li t4, FB
    add t2, t2, t4

    sb a3, 0(t2)

circle_next:
    addi t1, t1, 1
    ble t1, a2, circle_pixel

    addi t0, t0, 1
    ble t0, a2, circle_row

circle_done:
    ret

# draw_label(a0=x, a1=y, a2=glyph indices, a3=character count)
draw_label:
label_character:
    lbu t0, 0(a2)
    li t1, 5
    mul t0, t0, t1
    la t1, font
    add t0, t0, t1
    li t1, 0

label_row:
    lbu t2, 0(t0)

    add t3, a1, t1
    li t4, WIDTH
    mul t3, t3, t4
    add t3, t3, a0
    li t4, FB
    add t3, t3, t4

    li t4, 4
    li t5, 3

label_pixel:
    and t6, t2, t4
    beqz t6, label_skip_pixel
    li t6, BLACK
    sb t6, 0(t3)

label_skip_pixel:
    srli t4, t4, 1
    addi t3, t3, 1
    addi t5, t5, -1
    bnez t5, label_pixel

    addi t0, t0, 1
    addi t1, t1, 1
    li t6, 5
    blt t1, t6, label_row

    addi a0, a0, 4
    addi a2, a2, 1
    addi a3, a3, -1
    bnez a3, label_character
    ret
