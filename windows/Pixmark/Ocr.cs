using System.Drawing.Imaging;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace Pixmark;

/// <summary>Copies text from a picture with the text recognition that is built into Windows. Nothing leaves the PC.</summary>
internal static class Ocr
{
    /// <summary>Takes ownership of the bitmap.</summary>
    public static async void CopyText(Bitmap image)
    {
        try
        {
            string text = await Recognize(image);
            if (text.Length == 0)
            {
                Toast.Show("No text found");
                return;
            }
            Clipboard.SetText(text);
            string preview = text.Length > 60 ? text.Substring(0, 60) + "…" : text;
            Toast.Show("Text copied: " + preview.Replace("\n", " "), 2500);
        }
        catch (Exception)
        {
            Toast.Show("Text recognition is not available. Add a language in Windows Settings > Time & language.", 5000);
        }
        finally
        {
            image.Dispose();
        }
    }

    private static async Task<string> Recognize(Bitmap image)
    {
        OcrEngine? engine = OcrEngine.TryCreateFromUserProfileLanguages();
        if (engine == null) throw new InvalidOperationException("No OCR language");

        // Windows limits the picture size; shrink very large captures.
        Bitmap work = image;
        bool scaled = false;
        int max = (int)OcrEngine.MaxImageDimension;
        if (image.Width > max || image.Height > max)
        {
            double f = Math.Min((double)max / image.Width, (double)max / image.Height);
            work = new Bitmap(image, new Size((int)(image.Width * f), (int)(image.Height * f)));
            scaled = true;
        }
        try
        {
            using (var stream = new MemoryStream())
            {
                work.Save(stream, ImageFormat.Bmp);
                stream.Position = 0;
                using (var ras = stream.AsRandomAccessStream())
                {
                    BitmapDecoder decoder = await BitmapDecoder.CreateAsync(ras);
                    using (SoftwareBitmap bitmap = await decoder.GetSoftwareBitmapAsync())
                    {
                        OcrResult result = await engine.RecognizeAsync(bitmap);
                        string separator = Store.Current.KeepLineBreaks ? "\n" : " ";
                        return string.Join(separator, result.Lines.Select(l => l.Text)).Trim();
                    }
                }
            }
        }
        finally
        {
            if (scaled) work.Dispose();
        }
    }
}
