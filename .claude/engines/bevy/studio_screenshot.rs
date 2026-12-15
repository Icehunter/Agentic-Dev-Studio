//! Optional one-shot capture plugin for a graphical Bevy 0.19 application.

use std::{
    fs::{self, OpenOptions},
    io::{Cursor, Write},
    path::{Path, PathBuf},
    time::Duration,
};

use bevy::{
    prelude::*,
    render::view::screenshot::{Screenshot, ScreenshotCaptured},
    window::PrimaryWindow,
};

/// Install only in a capture run. The application exits after capture or error.
pub struct StudioScreenshot {
    pub output: PathBuf,
    pub settle: Duration,
}

#[derive(Resource)]
struct Capture {
    output: PathBuf,
    settle: Duration,
    requested: bool,
    updates: u32,
}

impl Plugin for StudioScreenshot {
    fn build(&self, app: &mut App) {
        app.insert_resource(Capture {
            output: self.output.clone(),
            settle: self.settle,
            requested: false,
            updates: 0,
        })
        .add_systems(Update, request_capture);
    }
}

fn request_capture(
    mut commands: Commands,
    time: Res<Time<Real>>,
    mut capture: ResMut<Capture>,
    primary: Query<(), With<PrimaryWindow>>,
    mut exit: MessageWriter<AppExit>,
) {
    let elapsed = time.elapsed();
    if elapsed > capture.settle.saturating_add(Duration::from_secs(30)) {
        eprintln!("studio screenshot: window or capture unavailable before timeout");
        exit.write(AppExit::error());
        return;
    }

    capture.updates = capture.updates.saturating_add(1);
    if capture.requested || capture.updates < 10 || elapsed < capture.settle || primary.is_empty() {
        return;
    }

    capture.requested = true;
    commands
        .spawn(Screenshot::primary_window())
        .observe(save_capture);
}

fn save_capture(
    event: On<ScreenshotCaptured>,
    capture: Res<Capture>,
    mut exit: MessageWriter<AppExit>,
) {
    match encode_and_save(&event.image, &capture.output) {
        Ok(()) => {
            println!("studio screenshot: {}", capture.output.display());
            exit.write(AppExit::Success);
        }
        Err(error) => {
            eprintln!("studio screenshot: {}: {error}", capture.output.display());
            exit.write(AppExit::error());
        }
    }
}

fn encode_and_save(image: &Image, output: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let image = image.clone().try_into_dynamic()?.to_rgb8();
    let mut png = Cursor::new(Vec::new());
    image.write_to(&mut png, image::ImageFormat::Png)?;
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output)?;
    if let Err(error) = file.write_all(png.get_ref()).and_then(|()| file.sync_all()) {
        drop(file);
        let _ = fs::remove_file(output);
        return Err(error.into());
    }

    Ok(())
}
