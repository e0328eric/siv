package siv

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:c"

// Use the requested vendor packages
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

// --- Constants ---
MAX_SCREEN_WIDTH  :: 2400
MAX_IMAGE_HEIGHT  :: 1350

// --- Structs ---
Image :: struct {
    texture:  ^sdl.Texture,
    filename: string,
    width:    f32,
    height:   f32,
}

ProgramArgs :: struct {
    ratio:     f32,
    filenames: [dynamic]string,
    show_help: bool,
}

// --- Main ---
main :: proc() {
    // 1. Parse Arguments
    args := parse_args()
    defer delete(args.filenames)

    if args.show_help {
        print_help()
        return
    }

    // 2. Initialize SDL3
    // SDL3_image does not usually require explicit Init for loading, 
    // but SDL3 Video does.
    if !sdl.Init({.VIDEO}) {
        fmt.println("SDL_Init Failed")
        return
    }
    defer sdl.Quit()

    // 3. Create Window & Renderer
    window: ^sdl.Window
    renderer: ^sdl.Renderer
    
    // SDL3 uses flags differently, 0 is fine for default window
    if !sdl.CreateWindowAndRenderer("SDL3 WebP Viewer", 800, 600, {}, &window, &renderer) {
        fmt.println("Window Creation Failed")
        return
    }
    defer sdl.DestroyWindow(window)
    defer sdl.DestroyRenderer(renderer)

    // 4. Setup Image List
    images := make([dynamic]Image, 0, len(args.filenames))
    defer {
        for &image in images {
            if image.texture != nil {
                sdl.DestroyTexture(image.texture)
            }
        }
        delete(images)
    }

    for name in args.filenames {
        append(&images, Image{
            texture  = nil,
            filename = name,
        })
    }

    // Load first batch
    load_images_range(renderer, &images, 0, 10)

    // 5. State Variables
    idx := 0
    allow_scale := false
    running := true
    scale_factor := args.ratio > 0 ? args.ratio : 1.0

    update_window_title(window, images[idx].filename, idx, len(images))

    // 6. Main Loop
    for running {
        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                running = false
            
            case .KEY_DOWN:
                switch event.key.key {
                case sdl.K_Q:
                    running = false
                case sdl.K_E:
                    allow_scale = !allow_scale
                
                // Navigation
                case sdl.K_A, sdl.K_LEFT:
                    idx = (idx == 0) ? len(images) - 1 : idx - 1
                    load_images_range(renderer, &images, idx, 10)
                    update_window_title(window, images[idx].filename, idx, len(images))
                
                case sdl.K_D, sdl.K_RIGHT:
                    idx = (idx + 1 >= len(images)) ? 0 : idx + 1
                    load_images_range(renderer, &images, idx, 10)
                    update_window_title(window, images[idx].filename, idx, len(images))
                }
            }
        }

        // --- Logic ---
        current_img := &images[idx]
        
        // If failed to load (corrupt file?), just clear screen and continue
        if current_img.texture == nil {
            sdl.SetRenderDrawColor(renderer, 50, 0, 0, 255) // Dark Red error bg
            sdl.RenderClear(renderer)
            sdl.RenderPresent(renderer)
            continue
        }

        final_scale := allow_scale ? scale_factor : 1.0
        target_w := current_img.width * final_scale
        target_h := current_img.height * final_scale

        // Responsive Window Resizing
        w, h: c.int
        sdl.GetWindowSize(window, &w, &h)
        if f32(w) != target_w || f32(h) != target_h {
            sdl.SetWindowSize(window, c.int(target_w), c.int(target_h))
        }

        // --- Rendering ---
        sdl.SetRenderDrawColor(renderer, 20, 20, 20, 255) // Dark Grey
        sdl.RenderClear(renderer)

        // SDL3 Render Texture: passing nil for rects fills the target
        sdl.RenderTexture(renderer, current_img.texture, nil, nil)

        sdl.RenderPresent(renderer)
    }
}

// --- Helpers ---

load_images_range :: proc(renderer: ^sdl.Renderer, images: ^[dynamic]Image, center_idx: int, range: int) {
    count := len(images)
    start := center_idx
    end   := center_idx + range
    if end > count { end = count }

    for i in start..<end {
        img_entry := &images[i]
        if img_entry.texture != nil { continue }

        c_name := strings.clone_to_cstring(img_entry.filename, context.temp_allocator)
        
        // --- SDL3_image Loading ---
        // This function automatically detects WebP, PNG, JPG, etc.
        texture := img.LoadTexture(renderer, c_name)

        if texture != nil {
            img_entry.texture = texture
            
            // Get Dimensions (SDL3 uses float pointers for size)
            w, h: f32
            sdl.GetTextureSize(texture, &w, &h)
            
            // Apply size constraints
            if h > MAX_IMAGE_HEIGHT {
                scale := MAX_IMAGE_HEIGHT / h
                w = w * scale
                h = MAX_IMAGE_HEIGHT
            }
            if w > MAX_SCREEN_WIDTH {
                scale := MAX_SCREEN_WIDTH / w
                w = MAX_SCREEN_WIDTH
                h = h * scale
            }

            img_entry.width = w
            img_entry.height = h
        } else {
            fmt.printf("Failed to load: %s\n", img_entry.filename)
        }
    }
}

update_window_title :: proc(window: ^sdl.Window, filename: string, idx: int, total: int) {
    title := fmt.tprintf("[%d/%d] %s", idx+1, total, filename)
    c_title := strings.clone_to_cstring(title, context.temp_allocator)
    sdl.SetWindowTitle(window, c_title)
}

parse_args :: proc() -> ProgramArgs {
    args := ProgramArgs{
        ratio = 0.0,
        filenames = make([dynamic]string),
    }

    if len(os.args) < 2 {
        args.show_help = true
        return args
    }

    skip_next := false
    for arg, i in os.args[1:] {
        if skip_next { skip_next = false; continue }
        
        if arg == "-h" || arg == "--help" {
            args.show_help = true
            return args
        } else if arg == "--ratio" {
            if i + 2 < len(os.args) {
                if val, ok := strconv.parse_f32(os.args[i+2]); ok {
                    args.ratio = val / 100.0
                    skip_next = true
                }
            }
        } else {
            append(&args.filenames, arg)
        }
    }
    return args
}

print_help :: proc() {
    fmt.println("Usage: webp_viewer [options] FILENAMES...")
    fmt.println("Options:")
    fmt.println("  --ratio <percentage>  Scale the image (e.g. 50 for 50%)")
    fmt.println("  -h, --help            Show this help")
}
