#include <cstdlib>
#include <cstring>
#include <iostream>
#include <optional>
#include <string>
#include <vector>

#include <SDL3/SDL.h>
#include <SDL3_image/SDL_image.h>

constexpr float MAX_SCREEN_WIDTH = 2400.0f;
constexpr float MAX_IMAGE_HEIGHT = 1350.0f;

struct Image {
    SDL_Texture* texture = nullptr;
    std::string filename;
    float width = 0.0f;
    float height = 0.0f;
};

struct ProgramArgs {
    float ratio = 0.0f; // 0 means "not specified"
    std::vector<std::string> filenames;
    bool show_help = false;
};

static void print_help() {
    std::cout << "Usage: webp_viewer [options] FILENAMES...\n";
    std::cout << "Options:\n";
    std::cout << "  --ratio <percentage>  Scale the image (e.g. 50 for 50%)\n";
    std::cout << "  -h, --help            Show this help\n";
}

static std::optional<float> parse_float(const char* s) {
    if (s == nullptr || *s == '\0') {
        return std::nullopt;
    }

    char* end = nullptr;
    const float value = std::strtof(s, &end);
    if (end == s || *end != '\0') {
        return std::nullopt;
    }
    return value;
}

static ProgramArgs parse_args(int argc, char** argv) {
    ProgramArgs args;

    if (argc < 2) {
        args.show_help = true;
        return args;
    }

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];

        if (arg == "-h" || arg == "--help") {
            args.show_help = true;
            return args;
        } else if (arg == "--ratio") {
            if (i + 1 < argc) {
                if (auto val = parse_float(argv[i + 1])) {
                    args.ratio = *val / 100.0f;
                    ++i;
                }
            }
        } else {
            args.filenames.emplace_back(arg);
        }
    }

    if (args.filenames.empty() && !args.show_help) {
        args.show_help = true;
    }

    return args;
}

static void update_window_title(SDL_Window* window,
                                const std::string& filename,
                                int idx,
                                int total) {
    const std::string title =
        "[" + std::to_string(idx + 1) + "/" + std::to_string(total) + "] " + filename;
    SDL_SetWindowTitle(window, title.c_str());
}

static void load_images_range(SDL_Renderer* renderer,
                              std::vector<Image>& images,
                              int center_idx,
                              int range) {
    const int count = static_cast<int>(images.size());
    const int start = center_idx;
    const int end = std::min(center_idx + range, count);

    for (int i = start; i < end; ++i) {
        Image& img_entry = images[i];
        if (img_entry.texture != nullptr) {
            continue;
        }

        SDL_Texture* texture = IMG_LoadTexture(renderer, img_entry.filename.c_str());
        if (texture == nullptr) {
            std::cerr << "Failed to load: " << img_entry.filename
                      << " (" << SDL_GetError() << ")\n";
            continue;
        }

        float w = 0.0f;
        float h = 0.0f;
        if (!SDL_GetTextureSize(texture, &w, &h)) {
            std::cerr << "Failed to get texture size: " << img_entry.filename
                      << " (" << SDL_GetError() << ")\n";
            SDL_DestroyTexture(texture);
            continue;
        }

        if (h > MAX_IMAGE_HEIGHT) {
            const float scale = MAX_IMAGE_HEIGHT / h;
            w *= scale;
            h = MAX_IMAGE_HEIGHT;
        }

        if (w > MAX_SCREEN_WIDTH) {
            const float scale = MAX_SCREEN_WIDTH / w;
            w = MAX_SCREEN_WIDTH;
            h *= scale;
        }

        img_entry.texture = texture;
        img_entry.width = w;
        img_entry.height = h;
    }
}

int main(int argc, char** argv) {
    const ProgramArgs args = parse_args(argc, argv);

    if (args.show_help) {
        print_help();
        return 0;
    }

    if (!SDL_Init(SDL_INIT_VIDEO)) {
        std::cerr << "SDL_Init failed: " << SDL_GetError() << '\n';
        return 1;
    }

    SDL_Window* window = nullptr;
    SDL_Renderer* renderer = nullptr;

    if (!SDL_CreateWindowAndRenderer("SDL3 WebP Viewer",
                                     800,
                                     600,
                                     0,
                                     &window,
                                     &renderer)) {
        std::cerr << "Window creation failed: " << SDL_GetError() << '\n';
        SDL_Quit();
        return 1;
    }

    std::vector<Image> images;
    images.reserve(args.filenames.size());
    for (const auto& name : args.filenames) {
        images.push_back(Image{
            .texture = nullptr,
            .filename = name,
            .width = 0.0f,
            .height = 0.0f
        });
    }

    load_images_range(renderer, images, 0, 10);

    int idx = 0;
    bool allow_scale = false;
    bool running = true;
    const float scale_factor = (args.ratio > 0.0f) ? args.ratio : 1.0f;

    update_window_title(window, images[idx].filename, idx, static_cast<int>(images.size()));

    while (running) {
        SDL_Event event;
        while (SDL_PollEvent(&event)) {
            switch (event.type) {
                case SDL_EVENT_QUIT:
                    running = false;
                    break;

                case SDL_EVENT_KEY_DOWN:
                    switch (event.key.key) {
                        case SDLK_Q:
                            running = false;
                            break;

                        case SDLK_E:
                            allow_scale = !allow_scale;
                            break;

                        case SDLK_A:
                        case SDLK_LEFT:
                            idx = (idx == 0) ? static_cast<int>(images.size()) - 1 : idx - 1;
                            load_images_range(renderer, images, idx, 10);
                            update_window_title(window,
                                                images[idx].filename,
                                                idx,
                                                static_cast<int>(images.size()));
                            break;

                        case SDLK_D:
                        case SDLK_RIGHT:
                            idx = (idx + 1 >= static_cast<int>(images.size())) ? 0 : idx + 1;
                            load_images_range(renderer, images, idx, 10);
                            update_window_title(window,
                                                images[idx].filename,
                                                idx,
                                                static_cast<int>(images.size()));
                            break;

                        default:
                            break;
                    }
                    break;

                default:
                    break;
            }
        }

        Image& current_img = images[idx];

        if (current_img.texture == nullptr) {
            SDL_SetRenderDrawColor(renderer, 50, 0, 0, 255);
            SDL_RenderClear(renderer);
            SDL_RenderPresent(renderer);
            continue;
        }

        const float final_scale = allow_scale ? scale_factor : 1.0f;
        const float target_w = current_img.width * final_scale;
        const float target_h = current_img.height * final_scale;

        int w = 0;
        int h = 0;
        SDL_GetWindowSize(window, &w, &h);

        if (static_cast<float>(w) != target_w || static_cast<float>(h) != target_h) {
            SDL_SetWindowSize(window,
                              static_cast<int>(target_w),
                              static_cast<int>(target_h));
        }

        SDL_SetRenderDrawColor(renderer, 20, 20, 20, 255);
        SDL_RenderClear(renderer);

        SDL_RenderTexture(renderer, current_img.texture, nullptr, nullptr);

        SDL_RenderPresent(renderer);
    }

    for (auto& image : images) {
        if (image.texture != nullptr) {
            SDL_DestroyTexture(image.texture);
            image.texture = nullptr;
        }
    }

    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
