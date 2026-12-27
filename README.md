#  GetALT

**Generate ALT text with Apple Intelligence**

<img src="./images/getalt_title.png" alt="GetALT Title" width="991">

## Overview

GetALT is a macOS utility that uses Apple Intelligence to analyze images and generate ALT text, HTML image tags, and Markdown image syntax. Select image files in Finder and run a Quick Action to copy the generated results to the clipboard.

## Features

- On-device image analysis with Apple Intelligence
- HTML, Markdown, and Plain Text output
- ALT text generation in Japanese and English
- Batch processing of multiple images
- Automatic detection of image dimensions
- Customizable output using templates
- CLI mode for automation
- No external AI services or API keys required
- No background process required
- Free and open source (MIT License)

## Requirements

- macOS 27 or later
- Mac with Apple Silicon
- Apple Intelligence enabled and available (for AI-generated ALT text)

Supported image formats:

JPEG / PNG / GIF / WebP / AVIF

## Installation

1. Download the ZIP file from the [Releases](https://github.com/fixdot/getalt/releases) page.
2. Extract the ZIP file.
3. Move GetALT.app to the Applications folder.
4. Double-click the workflows you want to use in the Quick Actions folder and install them.

GetALT is signed with a Developer ID and notarized by Apple. During step 4, System Settings may open to Login Items & Extensions. You can close this window or enable and disable individual Quick Actions under Finder extensions as needed.

## Usage

Select image files in Finder and run the desired Quick Action from the context menu.

<img src="./images/Insert%20Quick%20Actions.png" alt="Select a Quick Action" width="700">

A progress bar is displayed during AI image analysis, and a notification lets you know when processing is complete.

| Quick Action        | Output Format         |
| ------------------- | --------------------- |
| GetALT (HTML)       | HTML img tag          |
| GetALT (Markdown)   | Markdown image syntax |
| GetALT (Plain Text) | ALT text only         |

When processing is complete, the results are copied to the clipboard. If multiple images are selected, they are processed in filename order, and the results are separated by line breaks.

<img src="./images/ALT%20content%20in%20English.png" alt="Clipboard containing two generated HTML image tags" width="1658">

### Settings

Launch GetALT.app directly to open the combined About and Settings window.

<img src="./images/About%20and%20Settings.png" alt="About and Settings window" width="412">

The ALT text generation language can be set to English or Japanese. **The default is English**.
The **Templates** and **Services** buttons open their respective folders.

### Access Permissions and Notifications



Depending on where your images are stored, macOS may ask for permission the first time GetALT accesses the folder.
Allow access if you want to process images in that folder. Completion notifications can also be managed in macOS settings.

## Templates

GetALT works with its default output formats without requiring any template files. Template files are only needed when you want to customize the output. Save custom templates as UTF-8 text files in the following folder:

```
~/Library/Application Support/GetALT/
```

### Template File Names

| File Name               | Output Format |
| ----------------------- | ------------- |
| template-html.txt       | HTML          |
| template-markdown.txt   | Markdown      |
| template-plain-text.txt | Plain Text    |

### Placeholders

Placeholders are special strings in a template that are replaced with actual values, such as the filename, ALT text, or image dimensions.

| Placeholder        | Description                                                  |
| ------------------ | ------------------------------------------------------------ |
| %filename%         | Filename with URL percent encoding                           |
| %rawfilename%      | Original filename                                            |
| %readablefilename% | Filename with readable characters, such as Japanese, preserved and others encoded as needed |
| %path%             | Absolute path to the image                                   |
| %alt%              | AI-generated ALT text                                        |
| %width%            | Image width in pixels                                        |
| %height%           | Image height in pixels                                       |

### Default Output Formats

**HTML**
```
<img src="%readablefilename%" alt="%alt%" width="%width%" height="%height%">
```
**Markdown**

```
![%alt%](%readablefilename%)
```

**Plain Text**

```
%alt%
```

### Customization Examples

Specify an image path and enable lazy loading:

```
<img src="./images/%readablefilename%" alt="%alt%" width="%width%" height="%height%" loading="lazy">
```
Retrieve image information only:

```
%rawfilename% | %width% × %height%
```

## CLI Mode

GetALT can also be used from Terminal with the following options.

| Option                  | Description                                                  |
| ----------------------- | ------------------------------------------------------------ |
| `--cli`                 | Run in CLI mode (must be specified first; optional for `--version` and `--help`) |
| `--html`                | Output in HTML format (default)                              |
| `--markdown`            | Output in Markdown format                                    |
| `--plain-text`          | Output in Plain Text format                                  |
| `--template <filename>` | Specify a custom template file in the Templates folder       |
| `--lang <language>`     | Generate ALT text in English (`en`) or Japanese (`ja`) for this run only; use the saved language setting if omitted |
| `--version`             | Display the version information                              |
| `--help`                | Display usage information and available options              |

Specify all options before the image filenames.

```
/Applications/GetALT.app/Contents/MacOS/getalt --cli --html "image.jpg"
```

Process multiple images:

```
/Applications/GetALT.app/Contents/MacOS/getalt --cli --markdown "image1.jpg" "image2.jpg"
```

Specify a custom template:

```
/Applications/GetALT.app/Contents/MacOS/getalt --cli --html --template template-custom.txt "image.jpg"
```

In CLI mode, images are processed in the order specified by the arguments. Results are written to standard output, and errors are written to standard error. The clipboard, notifications, and progress bar are not used.

| Exit Code | Meaning           |
| --------- | ----------------- |
| 0         | Success           |
| 1         | An error occurred |

## Custom Quick Actions

You can use custom templates directly from Finder by creating your own Quick Actions.

1. Create a template suited to your needs in the Templates folder (for example, **template-github.txt**).

   `<img src="./images/%readablefilename%" alt="%alt%" width="%width%">`

2. Duplicate GetALT (HTML).workflow in the Services folder and rename it (for example, **GetALT (GitHub).workflow**) to create your custom Quick Action.

3. Open the duplicated workflow, change the command in Run Shell Script as shown below, and save it.

   `/usr/bin/open -n -W -a "/Applications/GetALT.app" --args --html --template template-github.txt "$@"`

   The `--args` option of the macOS `open` command is required to pass subsequent arguments to GetALT.
   
   <img src="./images/Insert%20custom%20Quick%20Action.png" alt="Quick Action workflow" width="1778">

You can now use your custom template through your own Quick Action.

## FAQ

### How accurate is the generated ALT text?

Apple Intelligence does not always produce accurate results. Review and revise the generated text as necessary to reflect the intended use of the image and its context.

### How long does it take to process images?

Processing time depends on the performance of your Mac and the images being processed. Faster processing is expected on more powerful Macs, but performance has not been compared across different Mac models.

### Is there a limit to the number of images that can be processed at once?

GetALT does not impose its own limit on the number of images. However, macOS limits the total size of command-line arguments. When processing a large number of images, divide them into smaller batches. Large-scale image processing has not yet been tested.

### Can I retrieve image information without using AI?

Yes. By omitting %alt% from the template (for example, replacing alt="%alt%" with alt="" in HTML), you can output filenames, image dimensions, and other information without using Apple Intelligence. Skipping AI analysis also makes processing faster.

### Can I change the order of Quick Actions?

You can change the display order and enable or disable individual Quick Actions through Customize in Finder's Quick Actions menu.

### Why do Automator Workflow Runner processes remain running?

On macOS, Automator-related processes have been observed to remain running after Quick Actions finish. The same behavior was also reproduced with a simple workflow that does not use GetALT. Logging out or restarting your Mac clears these processes.

### **Why is ALT text generated in a different language from my settings?**

The `--lang` option takes precedence over the saved language setting. Check whether this option is specified in your custom Quick Action or CLI command.

## Privacy

Image analysis uses the on-device Apple Intelligence model. Images are not sent to external AI services.

## Uninstallation

Remove GetALT.app from the Applications folder, then delete the GetALT workflow files from the Services folder (~/Library/Services/). If you no longer need your custom templates, you can delete the entire GetALT template folder.

## Feedback

Please use [GitHub Issues](https://github.com/fixdot/getalt/issues) for bug reports, feature requests, and general feedback.

## License

GetALT is released under the MIT License.
Copyright © 2026 fix

## Repository

https://github.com/fixdot/getalt
