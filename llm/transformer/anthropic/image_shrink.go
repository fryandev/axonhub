// 职责: 压缩发往火山引擎（Volcengine）渠道请求体中的 base64 图片，规避其上游 16MB 请求体硬限制。
// 关联文件:
//   llm/transformer/anthropic/outbound.go
// 遵循的 Rules:
//   .agents/rules/go-general.md
// 注意事项:
//   仅对 PlatformVolcengine 生效；压缩会重编码为 JPEG，可能损失 PNG 透明通道与细节。
package anthropic

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/color"
	_ "image/gif"
	"image/jpeg"
	_ "image/png"
)

// Volcengine upstream routes (e.g. qwen4-max) enforce a hard 16MB HTTP request
// body limit. Long agent sessions accumulate base64 screenshots and hit that
// wall long before any token limit, which also breaks /compact. Shrink inline
// base64 images in the outgoing body so byte size tracks token usage instead.
const (
	imageShrinkBodyThreshold  = 8 << 20 // only engage on bodies >= 8MB
	imageShrinkMaxDim         = 1024    // px, longest edge
	imageShrinkMinDecodeBytes = 100 * 1024
	imageShrinkJPEGQuality    = 70
)

func shrinkImagesInBody(body []byte) []byte {
	if len(body) < imageShrinkBodyThreshold {
		return body
	}

	var root interface{}
	if err := json.Unmarshal(body, &root); err != nil {
		return body
	}

	if !walkAndShrinkImages(root) {
		return body
	}

	out, err := json.Marshal(root)
	if err != nil {
		return body
	}

	return out
}

func walkAndShrinkImages(node interface{}) bool {
	changed := false

	switch v := node.(type) {
	case map[string]interface{}:
		if t, _ := v["type"].(string); t == "image" {
			if src, ok := v["source"].(map[string]interface{}); ok {
				if st, _ := src["type"].(string); st == "base64" {
					if data, ok := src["data"].(string); ok {
						if shrunk, ok := shrinkBase64Image(data); ok {
							src["data"] = shrunk
							src["media_type"] = "image/jpeg"

							changed = true
						}
					}
				}
			}
		}

		for _, child := range v {
			if walkAndShrinkImages(child) {
				changed = true
			}
		}
	case []interface{}:
		for _, child := range v {
			if walkAndShrinkImages(child) {
				changed = true
			}
		}
	}

	return changed
}

func shrinkBase64Image(data string) (string, bool) {
	raw, err := base64.StdEncoding.DecodeString(data)
	if err != nil || len(raw) <= imageShrinkMinDecodeBytes {
		return "", false
	}

	img, _, err := image.Decode(bytes.NewReader(raw))
	if err != nil {
		return "", false
	}

	img = downscaleImage(img, imageShrinkMaxDim)

	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: imageShrinkJPEGQuality}); err != nil {
		return "", false
	}

	if buf.Len() >= len(raw) {
		return "", false
	}

	return base64.StdEncoding.EncodeToString(buf.Bytes()), true
}

// downscaleImage scales src so its longest edge is at most maxDim using a
// simple area-average (box) filter. Returns src unchanged when small enough.
func downscaleImage(src image.Image, maxDim int) image.Image {
	b := src.Bounds()
	w, h := b.Dx(), b.Dy()

	if w <= maxDim && h <= maxDim {
		return src
	}

	nw, nh := w, h
	if w >= h {
		nw = maxDim
		nh = h * maxDim / w
	} else {
		nh = maxDim
		nw = w * maxDim / h
	}

	if nw < 1 {
		nw = 1
	}

	if nh < 1 {
		nh = 1
	}

	dst := image.NewRGBA(image.Rect(0, 0, nw, nh))

	for y := range nh {
		y0 := b.Min.Y + y*h/nh
		y1 := b.Min.Y + (y+1)*h/nh

		if y1 <= y0 {
			y1 = y0 + 1
		}

		for x := range nw {
			x0 := b.Min.X + x*w/nw
			x1 := b.Min.X + (x+1)*w/nw

			if x1 <= x0 {
				x1 = x0 + 1
			}

			var r, g, bl, a, n uint32

			for yy := y0; yy < y1; yy++ {
				for xx := x0; xx < x1; xx++ {
					cr, cg, cb, ca := src.At(xx, yy).RGBA()
					r += cr
					g += cg
					bl += cb
					a += ca
					n++
				}
			}

			dst.SetRGBA(x, y, color.RGBA{
				R: uint8((r / n) >> 8),
				G: uint8((g / n) >> 8),
				B: uint8((bl / n) >> 8),
				A: uint8((a / n) >> 8),
			})
		}
	}

	return dst
}
