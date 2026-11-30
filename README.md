# Solar Aerials

支持 macOS 14 Sonoma 及更高版本，包括 macOS 15 Sequoia、macOS 26 Tahoe 和 macOS 27 Golden Gate。安装包为通用版本，适用于运行受支持 macOS 的 Apple 芯片和 Intel Mac。Apple 从 macOS 14 开始提供原生航拍壁纸。

[下载 macOS 安装包](https://github.com/oliver-nyk/solar-aerials/releases/latest)。

1. 退出菜单栏里仍在运行的旧版「金门壁纸」，再打开「Solar Aerials.app」。首次主动打开时，如果还未授权，macOS 会询问一次是否允许定位。设置窗口右上方的「风景地点」可选择航拍组。
2. 要让应用接管当前桌面，先在「系统设置 → 壁纸」选择任意一张下列组内的原生航拍。
3. 在应用中开启「自动切换壁纸」，然后在「切换时间」中选择「日出与日落」或「自定义时间」。

应用会沿用 macOS 记住的定位授权，不会在以后打开时重复询问。如果曾拒绝，可以点击「打开定位设置」，在「隐私与安全性 → 定位服务」中更改。

可选地点来自本机的 Apple 航拍目录。金门大桥、太浩湖、红杉国家公园等地点和时段按各系统提供的素材显示。某组选项只剩一段视频时仍可使用。目录为空时，可先打开系统壁纸设置以加载航拍目录，再回到应用。

应用界面跟随 macOS 的语言设置，支持英语、简体中文和繁体中文。其他语言使用英文界面。新版只运行一个实例，重复打开会回到已有实例。如果曾为旧版启用登录时启动，可以在系统设置中关闭旧副本的登录项，再在新版中启用。

## 定位失败

如果已经允许定位但 macOS 暂时无法返回位置，可以打开 Wi‑Fi 后点「重试定位」。也可以选择「使用时区估算」，按本机时区的代表城市计算近似日出和日落。这个选项只读取本机的时区数据，实际位置恢复后会优先使用 macOS 定位。

## 切换时间

在「自定义时间」模式下，点「编辑时间」为每一段航拍设置开始时间。取消勾选可将该航拍移出轮播，至少保留一段。每个风景地点的设置单独保存，每天按 Mac 的本地时间重复，自定义模式不需要定位。

每个地点沿用 Mac 所在地的太阳时刻。金门大桥在日出、日落前约 30 分钟、日落以及民用暮光结束时切换。有独立晨景的地点会在日出时显示晨景，白天画面通常在一小时后开始。某组缺少的时段会跳过，当前图像会留到下一个有相应素材的时段。应用使用 [NOAA 太阳位置公式](https://gml.noaa.gov/grad/solcalc/solareqns.PDF) 在本机计算时刻。

应用只使用已在 macOS 航拍缓存里的视频，应用内的地点选择和自动切换都不会下载视频。未缓存的视频在预览下标出。要获取它，可以之后手动打开系统壁纸设置，选择对应的 Apple 航拍。缺视频时保留当前壁纸。

默认仅在菜单栏显示。关闭窗口后应用可继续切换壁纸，点击菜单栏图标中的「打开设置窗口」可重新打开。可在设置窗口开启「在程序坞中显示」。自动切换通过当前 macOS 的壁纸配置格式更新原生资源 ID，由系统播放航拍动画。macOS 更新可能影响这个未公开接口。

## 屏幕保护程序

「同步屏幕保护程序」默认开启。桌面和屏幕保护程序使用同一段 Apple 原生航拍，并遵循同一套日出日落或自定义时间。若尚未选择支持的航拍，请先在「系统设置 → 壁纸」为壁纸或屏幕保护程序选择一张。停用同步后可以在系统设置中单独更改屏保。屏保何时开始播放由 macOS 的屏幕保护程序设置决定。

## 构建

在装有 Xcode 的 Mac 上，从源码目录运行 `bash ./build.sh`。应用生成在 `build/Solar Aerials.app`，使用本地临时签名。

## 图标

原图用内置图像生成工具编辑。图稿铺满圆角轮廓，按 macOS 图标比例封装为 `Resources/AppIcon.icns`。图标轮廓参考 [Apple 的图标设计说明](https://developer.apple.com/videos/play/wwdc2025/220/)。

> Edit target: the supplied existing Golden Gate Bridge sunset app-icon artwork. Preserve the familiar red suspension bridge with two towers and arcing cables, the warm yellow sun centered low behind it, the indigo-to-coral sky, and the blue bay at the base. Change the image into raw, square, completely opaque, full-bleed macOS app-icon artwork to be masked by the operating system. Remove its transparent padding and all rounded-rectangle edges: extend the sky and bay seamlessly across the edges and into absolutely all four corners. Pixels in every corner must be part of the sky or the water. Keep the two bridge towers, sun, and reflections recognizable and within the central safe area. Straight-on flat artwork, no icon tile silhouette inside the square, no outline, no frame, no bezel, no gray or white outer region, no shadow outside, no backdrop around the art, no perspective mockup, no text. Return only the full-bleed square artwork.
